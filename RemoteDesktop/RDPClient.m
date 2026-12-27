/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

//
// RDPClient.m
// Remote Desktop - RDP Client using FreeRDP
//

#import "RDPClient.h"
#import "RDPKeys.h"
#import <stdio.h>
#import <stdlib.h>
#import <string.h>
#import <unistd.h>
#import <errno.h>
#import "RDPLibrary.h"

// FreeRDP allocates this in place of its own context, which comes first
typedef struct {
    RDPLibContext context;
    RDPClient *client;
} RDPCustomContext;

// Set before the first connection starts
static const RDPLibFunctions *rdpLibrary = NULL;

@implementation RDPClient

@synthesize hostname = _hostname;
@synthesize port = _port;
@synthesize username = _username;
@synthesize password = _password;
@synthesize domain = _domain;
@synthesize connected = _connected;
@synthesize connecting = _connecting;
@synthesize width = _width;
@synthesize height = _height;
@synthesize depth = _depth;
@synthesize delegate = _delegate;

#pragma mark - Initialization

- (id)init
{
    self = [super init];
    if (self) {
        _rdpContext = NULL;
        _hostname = nil;
        _port = 3389;
        _username = nil;
        _password = nil;
        _domain = nil;
        _connected = NO;
        _connecting = NO;
        _width = 0;
        _height = 0;
        _depth = 0;
        _framebuffer = NULL;
        _framebufferSize = NSZeroSize;
        _connectionThread = nil;
        _shouldStop = NO;
        _delegate = nil;
    }
    return self;
}

- (void)dealloc
{
    // Nobody can be told any more: that would retain us again
    _delegate = nil;
    [self disconnect];
    [_hostname release];
    [_username release];
    [_password release];
    [_domain release];
    [super dealloc];
}

#pragma mark - FreeRDP Callbacks

static RDPLibBool rdp_post_connect(RDPLibInstance *instance)
{
    RDPCustomContext *customContext = (RDPCustomContext *)instance->context;
    RDPClient *client = customContext->client;
    
    NSDebugLLog(@"gwcomp", @"RDPClient: Post-connect callback");
    
    RDPLibGraphics *graphics = instance->context->graphics;
    if (!graphics) {
        if (!rdpLibrary->initGraphics(instance, RDPLibPixelFormatBGRA32)) {
            NSDebugLLog(@"gwcomp", @"RDPClient: Failed to initialize GDI");
            return NO;
        }
        graphics = instance->context->graphics;
    }
    
    client->_width = graphics->width;
    client->_height = graphics->height;
    client->_depth = 32;
    client->_framebufferSize = NSMakeSize(graphics->width, graphics->height);
    
    // Allocate framebuffer
    size_t bufferSize = client->_width * client->_height * 4;
    if (client->_framebuffer) {
        free(client->_framebuffer);
    }
    client->_framebuffer = (unsigned char *)malloc(bufferSize);
    
    if (!client->_framebuffer) {
        NSDebugLLog(@"gwcomp", @"RDPClient: Failed to allocate framebuffer");
        return NO;
    }
    
    NSDebugLLog(@"gwcomp", @"RDPClient: Connected with resolution %ldx%ld", (long)client->_width, (long)client->_height);
    
    return YES;
}

static void rdp_post_disconnect(RDPLibInstance *instance)
{
    RDPCustomContext *customContext = (RDPCustomContext *)instance->context;
    (void)customContext; // Unused but kept for consistency
    
    NSDebugLLog(@"gwcomp", @"RDPClient: Post-disconnect callback");
    
    if (instance->context->graphics) {
        rdpLibrary->freeGraphics(instance);
    }
}

static RDPLibBool rdp_begin_paint(RDPLibContext *context)
{
    RDPLibRegion *invalid = RDPLibraryInvalidRegion(rdpLibrary, context->graphics);
    if (invalid != NULL) {
        invalid->null = YES;
    }
    return YES;
}

static RDPLibBool rdp_end_paint(RDPLibContext *context)
{
    RDPCustomContext *customContext = (RDPCustomContext *)context;
    RDPClient *client = customContext->client;
    
    RDPLibGraphics *graphics = context->graphics;
    RDPLibRegion *invalid = RDPLibraryInvalidRegion(rdpLibrary, graphics);
    if (invalid == NULL || invalid->null) {
        return YES;
    }
    
    // Copy updated region to our framebuffer
    if (client->_framebuffer && graphics->primaryBuffer) {
        int x = invalid->x;
        int y = invalid->y;
        int w = invalid->w;
        int h = invalid->h;
        
        // Clamp to valid region
        if (x < 0) {
            x = 0;
        }
        if (y < 0) {
            y = 0;
        }
        if (x + w > client->_width) w = client->_width - x;
        if (y + h > client->_height) h = client->_height - y;
        
        if (w > 0 && h > 0) {
            int bytesPerPixel = 4;
            int stride = client->_width * bytesPerPixel;
            
            for (int row = 0; row < h; row++) {
                unsigned char *src = graphics->primaryBuffer + ((y + row) * (size_t)graphics->stride) + (x * bytesPerPixel);
                unsigned char *dst = client->_framebuffer + ((y + row) * stride) + (x * bytesPerPixel);
                memcpy(dst, src, w * bytesPerPixel);
            }
        }
        
        // Notify delegate
        if (client->_delegate && [client->_delegate respondsToSelector:@selector(rdpClient:framebufferDidUpdate:)]) {
            NSRect updateRect = NSMakeRect(x, y, w, h);
            [client performSelectorOnMainThread:@selector(notifyFramebufferUpdate:)
                                     withObject:[NSValue valueWithRect:updateRect]
                                  waitUntilDone:NO];
        }
    }
    
    return YES;
}

static void rdp_replace_string(char **string, NSString *value)
{
    free(*string);
    *string = value != nil ? strdup([value UTF8String]) : NULL;
}

// FreeRDP calls this when the computer wants a login and we gave none, or not
// all of it
static RDPLibBool rdp_authenticate(RDPLibInstance *instance, char **username, char **password, char **domain)
{
    RDPCustomContext *customContext = (RDPCustomContext *)instance->context;
    RDPClient *client = customContext->client;
    
    [client performSelectorOnMainThread:@selector(askForLogin) withObject:nil waitUntilDone:YES];
    if (!client->_hasLogin) {
        // FreeRDP 3 would go on without a login
        RDPLibraryAbortConnection(rdpLibrary, instance->context);
        return NO;
    }
    rdp_replace_string(username, client->_username);
    rdp_replace_string(password, client->_password);
    rdp_replace_string(domain, client->_domain);
    return YES;
}

- (void)askForLogin
{
    _hasLogin = !_shouldStop
        && [_delegate respondsToSelector:@selector(rdpClientNeedsLogin:)]
        && [_delegate rdpClientNeedsLogin:self];
}

- (void)setLoginUsername:(NSString *)username password:(NSString *)password
{
    NSRange backslash = [username rangeOfString:@"\\"];
    if (backslash.location != NSNotFound) {
        [self setDomain:[username substringToIndex:backslash.location]];
        username = [username substringFromIndex:NSMaxRange(backslash)];
    }
    [self setUsername:username];
    [self setPassword:password];
}

#pragma mark - Connection Management

- (BOOL)connectToHost:(NSString *)hostname port:(NSInteger)port
{
    return [self connectToHost:hostname port:port username:nil password:nil domain:nil];
}

- (BOOL)connectToHost:(NSString *)hostname port:(NSInteger)port 
             username:(NSString *)username password:(NSString *)password
{
    return [self connectToHost:hostname port:port username:username password:password domain:nil];
}

- (BOOL)connectToHost:(NSString *)hostname port:(NSInteger)port 
             username:(NSString *)username password:(NSString *)password 
               domain:(NSString *)domain
{
    if (_connecting || _connected) {
        NSDebugLLog(@"gwcomp", @"RDPClient: Already connecting or connected");
        return NO;
    }
    
    NSError *error = nil;
    rdpLibrary = RDPLibraryLoad(&error);
    if (rdpLibrary == NULL) {
        if (_delegate && [_delegate respondsToSelector:@selector(rdpClient:didReceiveError:)]) {
            [_delegate rdpClient:self didReceiveError:[error localizedDescription]];
        }
        return NO;
    }
    
    [_hostname release];
    _hostname = [hostname copy];
    _port = port;
    [_username release];
    _username = [username copy];
    [_password release];
    _password = [password copy];
    [_domain release];
    _domain = [domain copy];
    
    _connecting = YES;
    _shouldStop = NO;
    
    // Start connection in background thread
    _connectionThread = [[NSThread alloc] initWithTarget:self 
                                               selector:@selector(connectionThreadMain:) 
                                                 object:nil];
    [_connectionThread start];
    
    return YES;
}

- (void)disconnect
{
    NSDebugLLog(@"gwcomp", @"RDPClient: Disconnecting...");
    
    _shouldStop = YES;
    _connecting = NO;
    
    // The connection thread uses the connection, so only it may free it
    @synchronized (self) {
        if (_rdpContext) {
            RDPLibraryAbortConnection(rdpLibrary, (RDPLibContext *)_rdpContext);
        }
    }
    
    // Wait for connection thread to finish
    if (_connectionThread && ![_connectionThread isFinished]) {
        [_connectionThread cancel];
        for (int i = 0; i < 10 && ![_connectionThread isFinished]; i++) {
            [NSThread sleepForTimeInterval:0.1];
        }
    }
    // A thread still busy connecting keeps us alive and may yet write to the
    // framebuffer; -dealloc frees it then
    BOOL finished = _connectionThread == nil || [_connectionThread isFinished];
    [_connectionThread release];
    _connectionThread = nil;
    
    if (finished && _framebuffer) {
        free(_framebuffer);
        _framebuffer = NULL;
    }
    
    _connected = NO;
    _width = 0;
    _height = 0;
    _depth = 0;
    _framebufferSize = NSZeroSize;
    
    // Notify delegate
    if (_delegate && [_delegate respondsToSelector:@selector(rdpClient:didDisconnect:)]) {
        [self performSelectorOnMainThread:@selector(notifyDisconnect:)
                               withObject:@"User requested disconnect"
                            waitUntilDone:NO];
    }
}

#pragma mark - Connection Thread

- (void)connectionThreadMain:(id)object
{
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    
    NSDebugLLog(@"gwcomp", @"RDPClient: Starting connection to %@:%ld", _hostname, (long)_port);
    
    // Enable FreeRDP verbose logging
    void *root = rdpLibrary->getRootLog();
    if (root) {
        rdpLibrary->setLogLevel(root, RDPLibLogLevelTrace);
        NSDebugLLog(@"gwcomp", @"RDPClient: FreeRDP verbose logging enabled (TRACE level)");
    } else {
        NSDebugLLog(@"gwcomp", @"RDPClient: WARNING - Could not get wLog root for verbose logging");
    }
    
    // Create FreeRDP instance
    RDPLibInstance *instance = rdpLibrary->newInstance();
    if (!instance) {
        NSDebugLLog(@"gwcomp", @"RDPClient: Failed to create FreeRDP instance");
        [self notifyConnectionResult:NO error:@"Failed to create RDP client"];
        goto cleanup;
    }
    
    // Allocate custom context
    instance->contextSize = sizeof(RDPCustomContext);
    
    if (!rdpLibrary->newContext(instance)) {
        NSDebugLLog(@"gwcomp", @"RDPClient: Failed to create RDP context");
        rdpLibrary->freeInstance(instance);
        [self notifyConnectionResult:NO error:@"Failed to create RDP context"];
        goto cleanup;
    }
    
    RDPCustomContext *customContext = (RDPCustomContext *)instance->context;
    customContext->client = self;
    @synchronized (self) {
        _rdpContext = customContext;
    }
    
    // Set callbacks
    instance->postConnect = rdp_post_connect;
    instance->postDisconnect = rdp_post_disconnect;
    instance->authenticate = rdp_authenticate;
    
    // Set paint callbacks
    instance->context->update->beginPaint = rdp_begin_paint;
    instance->context->update->endPaint = rdp_end_paint;
    
    // Configure settings
    void *settings = instance->context->settings;
    BOOL configured = rdpLibrary->setString(settings, rdpLibrary->keys.serverHostname, [_hostname UTF8String])
        && rdpLibrary->setUInt32(settings, rdpLibrary->keys.serverPort, (uint32_t)_port)
        && rdpLibrary->setUInt32(settings, rdpLibrary->keys.desktopWidth, 1024)
        && rdpLibrary->setUInt32(settings, rdpLibrary->keys.desktopHeight, 768)
        && rdpLibrary->setUInt32(settings, rdpLibrary->keys.colorDepth, 32)
        && rdpLibrary->setBool(settings, rdpLibrary->keys.softwareGraphics, YES)
        && rdpLibrary->setBool(settings, rdpLibrary->keys.ignoreCertificate, YES);
    
    if (configured && [_username length] > 0) {
        configured = rdpLibrary->setString(settings, rdpLibrary->keys.username, [_username UTF8String]);
    }
    if (configured && [_password length] > 0) {
        configured = rdpLibrary->setString(settings, rdpLibrary->keys.password, [_password UTF8String]);
    }
    if (configured && [_domain length] > 0) {
        configured = rdpLibrary->setString(settings, rdpLibrary->keys.domain, [_domain UTF8String]);
    }
    if (!configured) {
        [self notifyConnectionResult:NO error:@"The RDP library did not accept the connection settings."];
        goto cleanup;
    }
    
    NSDebugLLog(@"gwcomp", @"RDPClient: Attempting to connect to %@:%ld", _hostname, (long)_port);
    
    // Connect
    if (!rdpLibrary->connect(instance)) {
        uint32_t error = rdpLibrary->getLastError(instance->context);
        NSDebugLLog(@"gwcomp", @"RDPClient: Connection failed with error: 0x%08X", error);
        BOOL refused = error == RDPLibErrorAuthenticationFailed
            || error == RDPLibErrorLogonFailure
            || error == RDPLibErrorWrongPassword;
        [self notifyConnectionResult:NO error:refused
            ? @"The user name or password was not accepted."
            : [NSString stringWithFormat:@"RDP connection failed (error: 0x%08X)", error]];
        goto cleanup;
    }
    
    NSDebugLLog(@"gwcomp", @"RDPClient: Successfully connected to %@:%ld", _hostname, (long)_port);
    _connected = YES;
    _connecting = NO;
    
    [self notifyConnectionResult:YES error:nil];
    
    // Main event loop
    while (!_shouldStop && _connected) {
        if (!rdpLibrary->checkDescriptors(instance)) {
            if (rdpLibrary->shallDisconnect(instance->context)) {
                NSDebugLLog(@"gwcomp", @"RDPClient: Server disconnected");
                break;
            }
        }
        
        usleep(10000); // 10ms
    }
    
cleanup:
    NSDebugLLog(@"gwcomp", @"RDPClient: Connection thread ending");
    
    BOOL wasConnected = _connected;
    RDPCustomContext *endedContext;
    @synchronized (self) {
        endedContext = (RDPCustomContext *)_rdpContext;
        _rdpContext = NULL;
    }
    if (endedContext) {
        RDPLibInstance *endedInstance = endedContext->context.instance;
        
        if (wasConnected) {
            rdpLibrary->disconnect(endedInstance);
        }
        rdpLibrary->freeContext(endedInstance);
        rdpLibrary->freeInstance(endedInstance);
    }
    
    _connected = NO;
    _connecting = NO;
    
    // One that never came up was reported when it failed
    if (!_shouldStop && wasConnected) {
        [self notifyConnectionResult:NO error:@"Connection lost"];
    }
    
    [pool release];
}

- (void)notifyConnectionResult:(BOOL)success error:(NSString *)error
{
    if (_delegate) {
        NSDictionary *info = [NSDictionary dictionaryWithObjectsAndKeys:
                              [NSNumber numberWithBool:success], @"success",
                              error ? error : @"", @"error",
                              nil];
        [self performSelectorOnMainThread:@selector(notifyConnectionOnMainThread:)
                               withObject:info
                            waitUntilDone:NO];
    }
}

#pragma mark - Input Handling

- (void)sendKeyboardEvent:(NSUInteger)key pressed:(BOOL)pressed
{
    @synchronized (self) {
        if (!_connected || !_rdpContext) {
            return;
        }
    
        RDPCustomContext *customContext = (RDPCustomContext *)_rdpContext;
        RDPLibInstance *instance = customContext->context.instance;
    
        if (instance && instance->context->input) {
            // key is a scancode of RDPKeys: the code and its extended bit.
            uint16_t flags = pressed ? RDPLibKeyDown : RDPLibKeyRelease;
            if (RDPScancodeIsExtended((uint32_t)key)) {
                flags |= RDPLibKeyExtended;
            }
            rdpLibrary->sendKeyboardEvent(instance->context->input, flags,
                                              RDPScancodeCode((uint32_t)key));
        }
    }
}

- (void)sendMouseEvent:(NSPoint)position buttons:(NSUInteger)buttonMask
{
    @synchronized (self) {
        if (!_connected || !_rdpContext) {
            return;
        }
    
        RDPCustomContext *customContext = (RDPCustomContext *)_rdpContext;
        RDPLibInstance *instance = customContext->context.instance;
    
        if (instance && instance->context->input) {
            // Convert position to RDP coordinates (flip Y axis)
            int x = (int)position.x;
            int y = (int)(_height - position.y);
        
            // Clamp to valid range
            if (x < 0) {
                x = 0;
            }
            if (y < 0) {
                y = 0;
            }
            if (x >= _width) {
                x = _width - 1;
            }
            if (y >= _height) {
                y = _height - 1;
            }
        
            uint16_t flags = RDPLibPointerMove;
        
            if (buttonMask & 1) {
                flags |= RDPLibPointerButton1;
            }
            if (buttonMask & 2) {
                flags |= RDPLibPointerButton2;
            }
            if (buttonMask & 4) {
                flags |= RDPLibPointerButton3;
            }
        
            rdpLibrary->sendMouseEvent(instance->context->input, flags, x, y);
        }
    }
}

- (void)sendMouseMoveEvent:(NSPoint)position
{
    [self sendMouseEvent:position buttons:0];
}

- (void)sendMouseButtonEvent:(NSUInteger)button pressed:(BOOL)pressed position:(NSPoint)position
{
    @synchronized (self) {
        if (!_connected || !_rdpContext) {
            return;
        }
    
        RDPCustomContext *customContext = (RDPCustomContext *)_rdpContext;
        RDPLibInstance *instance = customContext->context.instance;
    
        if (instance && instance->context->input) {
            int x = (int)position.x;
            int y = (int)(_height - position.y);
        
            if (x < 0) {
                x = 0;
            }
            if (y < 0) {
                y = 0;
            }
            if (x >= _width) {
                x = _width - 1;
            }
            if (y >= _height) {
                y = _height - 1;
            }
        
            uint16_t flags = 0;
        
            switch (button) {
                case 1: flags = RDPLibPointerButton1; break;
                case 2: flags = RDPLibPointerButton2; break;
                case 3: flags = RDPLibPointerButton3; break;
            }
        
            if (pressed) {
                flags |= RDPLibPointerDown;
            }
        
            rdpLibrary->sendMouseEvent(instance->context->input, flags, x, y);
        }
    }
}

#pragma mark - Framebuffer Access

- (NSData *)framebufferData
{
    if (!_framebuffer || _width == 0 || _height == 0) {
        return nil;
    }
    
    size_t bufferSize = _width * _height * 4;
    return [NSData dataWithBytes:_framebuffer length:bufferSize];
}

- (NSImage *)framebufferImage
{
    if (!_framebuffer || _width == 0 || _height == 0) {
        return nil;
    }
    
    static unsigned char *staticConvertedBuffer = NULL;
    static size_t staticBufferSize = 0;
    
    size_t bufferSize = _width * _height * 4;
    
    if (staticBufferSize != bufferSize) {
        if (staticConvertedBuffer) {
            free(staticConvertedBuffer);
        }
        staticConvertedBuffer = (unsigned char *)malloc(bufferSize);
        staticBufferSize = bufferSize;
    }
    
    if (!staticConvertedBuffer) {
        return nil;
    }
    
    // Convert from BGRA to RGBA
    uint32_t *sourcePixels = (uint32_t*)_framebuffer;
    uint32_t *destPixels = (uint32_t*)staticConvertedBuffer;
    
    for (int i = 0; i < _width * _height; i++) {
        uint32_t pixel = sourcePixels[i];
        
        unsigned char blue = (pixel >> 0) & 0xFF;
        unsigned char green = (pixel >> 8) & 0xFF;
        unsigned char red = (pixel >> 16) & 0xFF;
        unsigned char alpha = (pixel >> 24) & 0xFF;
        
        destPixels[i] = (alpha << 24) | (blue << 16) | (green << 8) | red;
    }
    
    NSBitmapImageRep *bitmapRep = [[NSBitmapImageRep alloc] 
        initWithBitmapDataPlanes:&staticConvertedBuffer
                      pixelsWide:_width
                      pixelsHigh:_height
                   bitsPerSample:8
                 samplesPerPixel:4
                        hasAlpha:YES
                        isPlanar:NO
                  colorSpaceName:NSDeviceRGBColorSpace
                     bytesPerRow:_width * 4
                    bitsPerPixel:32];
    
    if (!bitmapRep) {
        return nil;
    }
    
    NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize(_width, _height)];
    [image setCacheMode:NSImageCacheAlways];
    [image addRepresentation:bitmapRep];
    [bitmapRep release];
    
    return [image autorelease];
}

#pragma mark - Main Thread Callback Helpers

- (void)notifyFramebufferUpdate:(NSValue *)rectValue
{
    NSRect rect = [rectValue rectValue];
    if (_delegate && [_delegate respondsToSelector:@selector(rdpClient:framebufferDidUpdate:)]) {
        [_delegate rdpClient:self framebufferDidUpdate:rect];
    }
}

- (void)notifyDisconnect:(NSString *)reason
{
    if (_delegate && [_delegate respondsToSelector:@selector(rdpClient:didDisconnect:)]) {
        [_delegate rdpClient:self didDisconnect:reason];
    }
}

- (void)notifyConnectionOnMainThread:(NSDictionary *)info
{
    BOOL success = [[info objectForKey:@"success"] boolValue];
    NSString *error = [info objectForKey:@"error"];
    
    if (success && [_delegate respondsToSelector:@selector(rdpClient:didConnect:)]) {
        [_delegate rdpClient:self didConnect:YES];
    } else if (!success) {
        if ([_delegate respondsToSelector:@selector(rdpClient:didConnect:)]) {
            [_delegate rdpClient:self didConnect:NO];
        }
        if (error && [error length] > 0 && [_delegate respondsToSelector:@selector(rdpClient:didReceiveError:)]) {
            [_delegate rdpClient:self didReceiveError:error];
        }
    }
}

@end
