/*
 * Copyright (c) 2025 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */


//
// GSNetworkUtilities.m
// GSAssistantFramework - Network Utilities
//

#import "GSNetworkUtilities.h"
#import "GSAssistantLocalization.h"
#import <netdb.h>
#import <sys/socket.h>
#import <sys/time.h>
#import <fcntl.h>

@implementation GSDownloader

@synthesize delegate = _delegate;
@synthesize isDownloading = _isDownloading;
@synthesize totalBytes = _totalBytes;
@synthesize receivedBytes = _receivedBytes;

- (id)init
{
    if (self = [super init]) {
        NSDebugLLog(@"gwcomp", @"GSDownloader: init");
        _isDownloading = NO;
        _totalBytes = 0;
        _receivedBytes = 0;
    }
    return self;
}

- (void)downloadFromURL:(NSString *)url toPath:(NSString *)path
{
    NSDebugLLog(@"gwcomp", @"GSDownloader: downloadFromURL: %@ toPath: %@", url, path);
    
    if (_isDownloading) {
        NSDebugLLog(@"gwcomp", @"GSDownloader: Already downloading, cancelling current download");
        [self cancelDownload];
    }
    
    _sourceURL = url;
    
    _destinationPath = path;
    
    _isDownloading = YES;
    _totalBytes = 0;
    _receivedBytes = 0;
    
    if ([url hasPrefix:@"file://"]) {
        [self copyLocalFile];
    } else {
        [self downloadRemoteFile];
    }
}

- (void)copyLocalFile
{
    NSDebugLLog(@"gwcomp", @"GSDownloader: copyLocalFile");
    
    // Extract file path from file:// URL
    NSString *sourcePath = [_sourceURL substringFromIndex:7]; // Remove "file://"
    
    NSFileManager *fileManager = [NSFileManager defaultManager];
    
    // Get file size first
    NSDictionary *attributes = [fileManager attributesOfItemAtPath:sourcePath error:nil];
    if (!attributes) {
        NSDebugLLog(@"gwcomp", @"GSDownloader: Error getting file attributes");
        [_delegate downloadCompleted:NO error:GSAFLocalizedString(@"Could not read source file", @"Download error")];
        _isDownloading = NO;
        return;
    }
    
    _totalBytes = [[attributes objectForKey:NSFileSize] longLongValue];
    
    // Start copying in background
    __weak typeof(self) weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        __strong typeof(weakSelf) strongSelf = weakSelf;
        if (strongSelf) {
            [strongSelf performFileCopy:sourcePath];
        }
    });
}

- (void)performFileCopy:(NSString *)sourcePath
{
    NSDebugLLog(@"gwcomp", @"GSDownloader: performFileCopy: %@", sourcePath);
    
    NSFileManager *fileManager = [NSFileManager defaultManager];
    
    // Open source file
    NSFileHandle *sourceFile = [NSFileHandle fileHandleForReadingAtPath:sourcePath];
    if (!sourceFile) {
        [_delegate downloadCompleted:NO error:GSAFLocalizedString(@"Could not open source file", @"Download error")];
        _isDownloading = NO;
        return;
    }
    
    // Create/open destination file
    if (![fileManager createFileAtPath:_destinationPath contents:nil attributes:nil]) {
        [_delegate downloadCompleted:NO error:GSAFLocalizedString(@"Could not create destination file", @"Download error")];
        [sourceFile closeFile];
        _isDownloading = NO;
        return;
    }
    
    NSFileHandle *destFile = [NSFileHandle fileHandleForWritingAtPath:_destinationPath];
    if (!destFile) {
        [_delegate downloadCompleted:NO error:GSAFLocalizedString(@"Could not open destination file for writing", @"Download error")];
        [sourceFile closeFile];
        _isDownloading = NO;
        return;
    }
    
    // Copy in chunks
    NSUInteger chunkSize = 1024 * 1024; // 1MB chunks
    _receivedBytes = 0;
    
    while (_isDownloading) {
        NSData *chunk = [sourceFile readDataOfLength:chunkSize];
        if ([chunk length] == 0) {
            break; // EOF
        }
        
        [destFile writeData:chunk];
        _receivedBytes += [chunk length];
        
        // Update progress on main thread
        float progress = (_totalBytes > 0) ? (float)_receivedBytes / (float)_totalBytes : 0.0;
        NSNumber *progressNumber = [NSNumber numberWithFloat:progress];
        __weak typeof(self) weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (strongSelf) {
                [strongSelf updateProgress:progressNumber];
            }
        });
    }
    
    [sourceFile closeFile];
    [destFile closeFile];
    
    if (_isDownloading) {
        [_delegate downloadCompleted:YES error:nil];
    }
    
    _isDownloading = NO;
}

- (void)downloadRemoteFile
{
    NSDebugLLog(@"gwcomp", @"GSDownloader: downloadRemoteFile using NSURLConnection");
    
    // Create the request
    NSURL *url = [NSURL URLWithString:_sourceURL];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    [request setTimeoutInterval:30.0];
    
    // Create destination file
    NSFileManager *fileManager = [NSFileManager defaultManager];
    if (![fileManager createFileAtPath:_destinationPath contents:nil attributes:nil]) {
        NSDebugLLog(@"gwcomp", @"GSDownloader: Could not create destination file");
        [_delegate downloadCompleted:NO error:GSAFLocalizedString(@"Could not create destination file", @"Download error")];
        _isDownloading = NO;
        return;
    }
    
    _outputFile = [NSFileHandle fileHandleForWritingAtPath:_destinationPath];
    if (!_outputFile) {
        NSDebugLLog(@"gwcomp", @"GSDownloader: Could not open destination file for writing");
        [_delegate downloadCompleted:NO error:GSAFLocalizedString(@"Could not open destination file for writing", @"Download error")];
        _isDownloading = NO;
        return;
    }
    
    // Start the connection
    _connection = [[NSURLConnection alloc] initWithRequest:request delegate:self];
    if (!_connection) {
        NSDebugLLog(@"gwcomp", @"GSDownloader: Could not create NSURLConnection");
        [_outputFile closeFile];
        _outputFile = nil;
        [_delegate downloadCompleted:NO error:GSAFLocalizedString(@"Could not create network connection", @"Download error")];
        _isDownloading = NO;
    }
}

#pragma mark - NSURLConnection Delegate Methods

- (void)connection:(NSURLConnection *)connection didReceiveResponse:(NSURLResponse *)response
{
    NSDebugLLog(@"gwcomp", @"GSDownloader: didReceiveResponse");
    
    if ([response isKindOfClass:[NSHTTPURLResponse class]]) {
        NSHTTPURLResponse *httpResponse = (NSHTTPURLResponse *)response;
        NSInteger statusCode = [httpResponse statusCode];
        
        if (statusCode >= 400) {
            NSDebugLLog(@"gwcomp", @"GSDownloader: HTTP error %ld", (long)statusCode);
            [self cancelDownload];
            [_delegate downloadCompleted:NO error:[NSString stringWithFormat:GSAFLocalizedString(@"HTTP error %ld", @"Download error with the HTTP status code"), (long)statusCode]];
            return;
        }
    }
    
    _totalBytes = [response expectedContentLength];
    _receivedBytes = 0;
    
    NSDebugLLog(@"gwcomp", @"GSDownloader: Expected content length: %lld bytes", _totalBytes);
}

- (void)connection:(NSURLConnection *)connection didReceiveData:(NSData *)data
{
    if (!_isDownloading) {
        return;
    }
    
    // Write data to file
    [_outputFile writeData:data];
    _receivedBytes += [data length];
    
    // Update progress
    float progress = 0.0;
    if (_totalBytes > 0) {
        progress = (float)_receivedBytes / (float)_totalBytes;
    } else {
        // Unknown size, show indeterminate progress
        progress = -1.0;
    }
    
    [_delegate downloadProgressChanged:progress bytesReceived:_receivedBytes totalBytes:_totalBytes];
}

- (void)connectionDidFinishLoading:(NSURLConnection *)connection
{
    NSDebugLLog(@"gwcomp", @"GSDownloader: connectionDidFinishLoading");
    
    [_outputFile closeFile];
    _outputFile = nil;
    
    _connection = nil;
    
    if (_isDownloading) {
        [_delegate downloadCompleted:YES error:nil];
    }
    
    _isDownloading = NO;
}

- (void)connection:(NSURLConnection *)connection didFailWithError:(NSError *)error
{
    NSDebugLLog(@"gwcomp", @"GSDownloader: didFailWithError: %@", [error localizedDescription]);
    
    [_outputFile closeFile];
    _outputFile = nil;
    
    _connection = nil;
    
    [_delegate downloadCompleted:NO error:[error localizedDescription]];
    _isDownloading = NO;
}

- (void)updateProgress:(NSNumber *)progressValue
{
    float progress = [progressValue floatValue];
    [_delegate downloadProgressChanged:progress bytesReceived:_receivedBytes totalBytes:_totalBytes];
}

- (void)cancelDownload
{
    NSDebugLLog(@"gwcomp", @"GSDownloader: cancelDownload");
    
    _isDownloading = NO;
    
    if (_connection) {
        [_connection cancel];
        _connection = nil;
    }
    
    if (_outputFile) {
        [_outputFile closeFile];
        _outputFile = nil;
    }
}

@end

@implementation GSHTTPClient

+ (NSData *)sendSynchronousRequest:(NSURLRequest *)request 
                 returningResponse:(NSHTTPURLResponse **)response 
                             error:(NSError **)error
{
    NSDebugLLog(@"gwcomp", @"GSHTTPClient: sendSynchronousRequest to %@", [[request URL] absoluteString]);
    
    NSHTTPURLResponse *urlResponse = nil;
    NSError *urlError = nil;
    NSData *data = [NSURLConnection sendSynchronousRequest:request
                                        returningResponse:&urlResponse
                                                    error:&urlError];
    
    if (response) {
        *response = urlResponse;
    }
    
    if (error) {
        *error = urlError;
    }
    
    return data;
}

+ (id)parseJSONFromData:(NSData *)data error:(NSError **)error
{
    if (!data) {
        return nil;
    }
    
    NSError *jsonError = nil;
    id result = [NSJSONSerialization JSONObjectWithData:data
                                                options:0
                                                  error:&jsonError];
    
    if (error) {
        *error = jsonError;
    }
    
    return result;
}

@end

@implementation GSNetworkUtilities

+ (BOOL)checkInternetConnectivity
{
    return [self checkInternetConnectivityWithTimeout:5];
}

+ (BOOL)checkInternetConnectivityWithTimeout:(int)timeout
{
    NSDebugLLog(@"gwcomp", @"GSNetworkUtilities: checkInternetConnectivity timeout=%d", timeout);
    
    // Use BSD sockets to establish a TCP connection.
    // Portable across all Unix-like platforms, no external tools needed,
    // no NSURLConnection/GNUstep runloop dependency, no SSL issues.
    struct addrinfo hints, *res;
    memset(&hints, 0, sizeof hints);
    hints.ai_family = AF_UNSPEC;
    hints.ai_socktype = SOCK_STREAM;
    
    int gai = getaddrinfo("github.com", "443", &hints, &res);
    if (gai != 0 || !res) {
        NSDebugLLog(@"gwcomp", @"GSNetworkUtilities: getaddrinfo failed: %s", gai_strerror(gai));
        return NO;
    }
    
    BOOL connected = NO;
    for (struct addrinfo *p = res; p; p = p->ai_next) {
        int fd = socket(p->ai_family, p->ai_socktype, p->ai_protocol);
        if (fd < 0) continue;
        
        // Non-blocking connect so we can timeout with select
        int flags = fcntl(fd, F_GETFL, 0);
        fcntl(fd, F_SETFL, flags | O_NONBLOCK);
        
        (void)connect(fd, p->ai_addr, p->ai_addrlen);
        
        struct timeval tv;
        tv.tv_sec = timeout;
        tv.tv_usec = 0;
        
        fd_set wset;
        FD_ZERO(&wset);
        FD_SET(fd, &wset);
        
        int rc = select(fd + 1, NULL, &wset, NULL, &tv);
        if (rc > 0) {
            int err = 0;
            socklen_t elen = sizeof err;
            getsockopt(fd, SOL_SOCKET, SO_ERROR, &err, &elen);
            if (err == 0) {
                connected = YES;
            }
        }
        
        close(fd);
        if (connected) break;
    }
    
    freeaddrinfo(res);
    NSDebugLLog(@"gwcomp", @"GSNetworkUtilities: Internet connection check result: %d", connected);
    return connected;
}

@end
