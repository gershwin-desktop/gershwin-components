/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 * NSArchiver binary parser using NSUnarchiver with real display.
 * Decompile uses X11 display; compile is headless (MGCompiler).
 */
#import "MGArchiverReader.h"
#import "MGTypes.h"
#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

#define PREFIX "GNUstep archive"

static inline uint16_t r16(const uint8_t *b) {
  return (uint16_t)b[0] << 8 | (uint16_t)b[1];
}
static inline uint32_t r32(const uint8_t *b) {
  return (uint32_t)b[0] << 24 | (uint32_t)b[1] << 16
       | (uint32_t)b[2] << 8  | (uint32_t)b[3];
}

@implementation MGArchiverReader

/* Initialize NSApp with the display server.  The default backend is the
 * one the system installs; naming another (such as xlib) makes AppKit
 * refuse to start where that bundle is missing. */
+ (void)ensureApp
{
  static BOOL ready = NO;
  if (ready) return;
  ready = YES;
  /* Earlier versions saved GSBackend=xlib in make_gorm's own defaults,
   * which would keep failing after an update; drop that value. */
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSString *domain = [[NSProcessInfo processInfo] processName];
  NSMutableDictionary *own = [[[defaults persistentDomainForName:domain]
    mutableCopy] autorelease];
  if ([[own objectForKey:@"GSBackend"] isEqual:@"xlib"]) {
    [own removeObjectForKey:@"GSBackend"];
    [defaults setPersistentDomain:own forName:domain];
    [defaults synchronize];
  }
  [NSApplication sharedApplication];
}

- (MGArchive *)parseArchiveFromData:(NSData *)data error:(NSError **)error
{
  unsigned pl = strlen(PREFIX);
  unsigned hl = pl + 36;
  if ([data length] < hl) {
    if (error) *error = [NSError errorWithDomain:@"MGReader"
      code:1 userInfo:@{NSLocalizedDescriptionKey: @"File too small"}];
    return nil;
  }
  const uint8_t *b = [data bytes];
  if (memcmp(b, PREFIX, pl)) {
    if (error) *error = [NSError errorWithDomain:@"MGReader"
      code:1 userInfo:@{NSLocalizedDescriptionKey: @"Not a GNUstep archive"}];
    return nil;
  }
  char h[37];
  memcpy(h, b + pl, 36); h[36] = '\0';
  unsigned sv, cc, oc, pc;
  if (sscanf(h, "%x:%x:%x:%x:", &sv, &cc, &oc, &pc) != 4) {
    if (error) *error = [NSError errorWithDomain:@"MGReader"
      code:1 userInfo:@{NSLocalizedDescriptionKey: @"Bad archive header"}];
    return nil;
  }

  MGArchive *archive = [[MGArchive alloc] init];
  archive.systemVersion = sv;
  archive.classCount = cc;
  archive.objectCount = oc;
  archive.pointerCount = pc;
  archive.classDefs = [NSMutableArray array];
  archive.objects = [NSMutableArray array];

  [[self class] ensureApp];

  /* Try NSUnarchiver. On failure (unknown classes), fall back to flat parse. */
  BOOL usedUnarchiver = NO;
  @try {
    NSUnarchiver *unarchiver;
    unarchiver = [[NSUnarchiver alloc] initForReadingWithData:data];
    id root = [unarchiver decodeObject];
    RELEASE(unarchiver);

    if (root) {
      usedUnarchiver = YES;
      NSMutableDictionary *ptrToId = [NSMutableDictionary dictionary];
      NSMutableArray *objList = [NSMutableArray array];
      [self _walk:root map:ptrToId list:objList];

      for (id decoded in objList) {
        MGArchiveObject *ao = [[MGArchiveObject alloc] init];
        ao.objectId = (int32_t)([objList indexOfObject:decoded] + 1);
        ao.decodedObject = decoded;
        ao.className = decoded ? NSStringFromClass([decoded class]) : @"(null)";
        ao.namedProperties = [NSMutableDictionary dictionary];
        if (decoded)
          [self _extractProperties:decoded into:ao.namedProperties ptrToId:ptrToId];
        [archive.objects addObject:ao];
        RELEASE(ao);
      }

      NSMutableSet *seen = [NSMutableSet set];
      for (MGArchiveObject *ao in archive.objects) {
        if (ao.className && ![seen containsObject:ao.className]) {
          [seen addObject:ao.className];
          MGClassDef *cd = [[MGClassDef alloc] init];
          cd.name = ao.className; cd.version = 0;
          [archive.classDefs addObject:cd]; RELEASE(cd);
        }
      }
    }
  } @catch (NSException *e) {
    /* NSUnarchiver failed - fall through to flat parse */
  }

  if (!usedUnarchiver) {
    [self _flatParse:data into:archive];
  }

  return AUTORELEASE(archive);
}

/* Walk decoded objects via ivar introspection, assign IDs in encounter order */
- (void)_walk:(id)obj map:(NSMutableDictionary *)map list:(NSMutableArray *)list
{
  if (!obj) return;
  NSValue *key = [NSValue valueWithPointer:(const void *)obj];
  if ([map objectForKey:key]) return;
  [map setObject:@([list count] + 1) forKey:key];
  [list addObject:obj];

  unsigned cnt = 0;
  Ivar *ivars = class_copyIvarList([obj class], &cnt);
  for (unsigned i = 0; i < cnt; i++) {
    const char *type = ivar_getTypeEncoding(ivars[i]);
    if (type && *type == _C_ID) {
      id val = object_getIvar(obj, ivars[i]);
      [self _walk:val map:map list:list];
    }
  }
  free(ivars);
  if ([obj isKindOfClass:[NSArray class]]) {
    for (id e in (NSArray *)obj) [self _walk:e map:map list:list];
  } else if ([obj isKindOfClass:[NSDictionary class]]) {
    for (id k in [(NSDictionary *)obj allKeys]) {
      [self _walk:[(NSDictionary *)obj objectForKey:k] map:map list:list];
      [self _walk:k map:map list:list];
    }
  } else if ([obj isKindOfClass:[NSSet class]]) {
    for (id e in (NSSet *)obj) [self _walk:e map:map list:list];
  }
}

/* Extract ivar values as named properties with @N references */
- (void)_extractProperties:(id)obj into:(NSMutableDictionary *)props
                    ptrToId:(NSDictionary *)ptrToId
{
  unsigned cnt = 0;
  Ivar *ivars = class_copyIvarList([obj class], &cnt);
  for (unsigned i = 0; i < cnt; i++) {
    NSString *name = [NSString stringWithUTF8String:ivar_getName(ivars[i])];
    const char *type = ivar_getTypeEncoding(ivars[i]);
    if (!type) continue;
    id value = nil;
    ptrdiff_t off = ivar_getOffset(ivars[i]);
    void *ptr = (char *)obj + off;
    switch (*type) {
      case _C_ID: {
        id iv = object_getIvar(obj, ivars[i]);
        if (!iv) { value = [NSNull null]; break; }
        NSValue *k = [NSValue valueWithPointer:(const void *)iv];
        NSNumber *rid = [ptrToId objectForKey:k];
        value = rid ? [NSString stringWithFormat:@"@%d", [rid intValue]] : [iv description];
        break;
      }
      case _C_CLASS: { Class c = *(Class *)ptr; value = c ? NSStringFromClass(c) : (id)[NSNull null]; break; }
      case _C_SEL:   { SEL s = *(SEL *)ptr; value = s ? NSStringFromSelector(s) : (id)[NSNull null]; break; }
      case _C_CHR:  value = [NSNumber numberWithChar:*(char *)ptr]; break;
      case _C_UCHR: value = [NSNumber numberWithUnsignedChar:*(unsigned char *)ptr]; break;
      case _C_SHT:  value = [NSNumber numberWithShort:*(short *)ptr]; break;
      case _C_USHT: value = [NSNumber numberWithUnsignedShort:*(unsigned short *)ptr]; break;
      case _C_INT:  value = [NSNumber numberWithInt:*(int *)ptr]; break;
      case _C_UINT: value = [NSNumber numberWithUnsignedInt:*(unsigned int *)ptr]; break;
      case _C_LNG:  value = [NSNumber numberWithLong:*(long *)ptr]; break;
      case _C_ULNG: value = [NSNumber numberWithUnsignedLong:*(unsigned long *)ptr]; break;
      case _C_LNG_LNG:  value = [NSNumber numberWithLongLong:*(long long *)ptr]; break;
      case _C_ULNG_LNG: value = [NSNumber numberWithUnsignedLongLong:*(unsigned long long *)ptr]; break;
      case _C_FLT:  value = [NSNumber numberWithFloat:*(float *)ptr]; break;
      case _C_DBL:  value = [NSNumber numberWithDouble:*(double *)ptr]; break;
      case _C_BOOL: { BOOL bv = *(BOOL *)ptr; value = [[[MGBoolBox alloc] initWithBool:bv] autorelease]; break; }
      case _C_CHARPTR: {
        char *s = *(char **)ptr;
        value = s ? [NSString stringWithUTF8String:s] : (id)[NSNull null];
        break;
      }
      default: {
        NSUInteger size = 0, align = 0;
        NSGetSizeAndAlignment(type, &size, &align);
        if (size > 0 && size < 4096)
          value = [NSData dataWithBytes:ptr length:size];
        break;
      }
    }
    if (value) [props setObject:value forKey:name];
  }
  free(ivars);
}

/*
 * The values of an archive stream, in the order they were written.
 *
 * Every value carries its tag, so the stream can be read without knowing
 * the classes that wrote it.  An object written for the first time (a
 * _GSC_ID tag without the xref bit) is followed by its class and then by
 * whatever its encoder wrote, which simply continues the sequence; so are
 * the members of a structure and the value a pointer points to.  Each
 * MGValue keeps the exact bytes it was read from in rawData, which the
 * writers copy unchanged: values read here are written back byte for byte.
 */
static NSError *_valueError(NSString *what, unsigned pos)
{
  return [NSError errorWithDomain:@"MGReader" code:2 userInfo:@{
    NSLocalizedDescriptionKey:
      [NSString stringWithFormat:@"%@ at byte %u", what, pos]}];
}

/* The width of the number a scalar tag introduces, or 0 if it is none. */
static unsigned _scalarWidth(uint8_t tag)
{
  switch (tag & GSC_MASK) {
    case GSC_CHR: case GSC_UCHR: case GSC_BOOL: return 1;
    case GSC_SHT: case GSC_USHT: return 2;
    case GSC_FLT: return 4;
    case GSC_DBL: return 8;
    case GSC_INT: case GSC_UINT: case GSC_LNG: case GSC_ULNG:
    case GSC_LNG_LNG: case GSC_ULNG_LNG:
      switch (tag & GSC_SIZE) {
        case GSC_I16: return 2;
        case GSC_I32: return 4;
        case GSC_I64: return 8;
        default: return 16;
      }
    default: return 0;
  }
}

/* Reads a scalar of the given width into v; big-endian, as written. */
static void _setScalar(MGValue *v, uint8_t tag, const uint8_t *b, unsigned w)
{
  uint64_t u = 0;
  unsigned n = w > 8 ? 8 : w;
  for (unsigned i = w - n; i < w; i++) u = (u << 8) | b[i];
  switch (tag & GSC_MASK) {
    case GSC_FLT: {
      uint32_t bits = (uint32_t)u; float f;
      memcpy(&f, &bits, 4); v.floatValue = f; v.doubleValue = f;
      return;
    }
    case GSC_DBL: {
      double d; memcpy(&d, &u, 8); v.doubleValue = d;
      return;
    }
    case GSC_BOOL: v.boolValue = (u != 0); v.uintValue = u; v.intValue = (int64_t)u; return;
    case GSC_CHR: case GSC_SHT: case GSC_INT: case GSC_LNG: case GSC_LNG_LNG: {
      /* Sign-extend from the written width. */
      int64_t sv = (n < 8 && (u >> (n * 8 - 1)) & 1)
        ? (int64_t)(u | (~(uint64_t)0 << (n * 8))) : (int64_t)u;
      v.intValue = sv; v.uintValue = u;
      return;
    }
    default: v.uintValue = u; v.intValue = (int64_t)u; return;
  }
}

/* Reads the cross-reference number whose size the tag gives. */
static BOOL _readXref(const uint8_t *b, unsigned len, unsigned *p,
                      uint8_t tag, uint32_t *xref)
{
  unsigned n = 0;
  switch (tag & GSC_SIZE) {
    case GSC_X_0: *xref = 0; return YES;
    case GSC_X_1: n = 1; break;
    case GSC_X_2: n = 2; break;
    default: n = 4; break;
  }
  if (*p + n > len) return NO;
  uint32_t x = 0;
  for (unsigned i = 0; i < n; i++) x = (x << 8) | b[*p + i];
  *p += n;
  *xref = x;
  return YES;
}

static NSString *_stringAt(const uint8_t *b, unsigned len)
{
  NSString *s = [[NSString alloc] initWithBytes:b length:len
                                       encoding:NSUTF8StringEncoding];
  if (!s) s = [[NSString alloc] initWithBytes:b length:len
                                     encoding:NSISOLatin1StringEncoding];
  return AUTORELEASE(s);
}

/* Reads one value at *p and appends it (and, for an array, its elements as
   children) to out.  Returns NO when the bytes are not a value. */
static BOOL _readValue(const uint8_t *b, unsigned len, unsigned *p,
                       NSMutableArray *out, NSError **error)
{
  unsigned start = *p;
  if (start >= len) {
    if (error) *error = _valueError(@"Value expected", start);
    return NO;
  }
  uint8_t tag = b[(*p)++];
  uint8_t base = tag & GSC_MASK;
  MGValue *v = [MGValue valueWithTag:tag];

  if (tag & GSC_XREF) {
    /* A reference to something written before, or nil (no number). */
    uint32_t x = 0;
    if (base < GSC_ID || base > GSC_CID
        || !_readXref(b, len, p, tag, &x)) {
      if (error) *error = _valueError(@"Bad reference", start);
      return NO;
    }
    v.xref = x;
  } else {
    switch (base) {
      case GSC_ID: case GSC_CID: case GSC_PTR: {
        /* First appearance: what follows (class, contents, or the value
           pointed to) is read as the next values of the sequence. */
        uint32_t x = 0;
        if (!_readXref(b, len, p, tag, &x)) {
          if (error) *error = _valueError(@"Truncated reference", start);
          return NO;
        }
        v.xref = x;
        break;
      }
      case GSC_CLASS: {
        /* A class and its superclasses not written before, each with a
           number, name and version, ended by an empty tag. */
        unsigned q = start;
        BOOL first = YES;
        while (q < len && (b[q] & GSC_MASK) == GSC_CLASS && !(b[q] & GSC_XREF)) {
          uint8_t ct = b[q++];
          uint32_t x = 0;
          if (!_readXref(b, len, &q, ct, &x) || q + 2 > len) break;
          unsigned nl = (b[q] << 8) | b[q + 1]; q += 2;
          if (q + nl + 4 > len) { q = len + 1; break; }
          NSString *name = _stringAt(b + q, nl);
          q += nl;
          uint32_t ver = r32(b + q); q += 4;
          /* The value stands for the class itself; its superclasses are
             only kept in the bytes. */
          if (first) {
            v.xref = x;
            v.stringValue = name;
            v.uintValue = ver;
            first = NO;
          }
        }
        if (first || q >= len || b[q] != GSC_NONE) {
          if (error) *error = _valueError(@"Bad class list", start);
          return NO;
        }
        *p = q + 1;
        break;
      }
      case GSC_SEL: {
        uint32_t x = 0;
        if (!_readXref(b, len, p, tag, &x) || *p + 4 > len) {
          if (error) *error = _valueError(@"Truncated selector", start);
          return NO;
        }
        unsigned ln = r16(b + *p), lt = r16(b + *p + 2);
        *p += 4;
        if (*p + ln + lt > len) {
          if (error) *error = _valueError(@"Truncated selector", start);
          return NO;
        }
        v.xref = x;
        v.stringValue = _stringAt(b + *p, ln);
        *p += ln + lt;
        break;
      }
      case GSC_CHARPTR: {
        uint32_t x = 0;
        if (!_readXref(b, len, p, tag, &x) || *p + 4 > len) {
          if (error) *error = _valueError(@"Truncated string", start);
          return NO;
        }
        uint32_t sl = r32(b + *p);
        *p += 4;
        if (sl > len - *p) {
          if (error) *error = _valueError(@"Truncated string", start);
          return NO;
        }
        v.xref = x;
        v.stringValue = _stringAt(b + *p, sl);
        *p += sl;
        break;
      }
      case GSC_STRUCT_B:
        /* The members follow as the next values. */
        break;
      case GSC_ARY_B: {
        /* A fixed-size array written as a value is tagged twice. */
        if (*p < len && b[*p] == GSC_ARY_B) break;
        if (*p + 4 > len) {
          if (error) *error = _valueError(@"Truncated array", start);
          return NO;
        }
        uint64_t count = r32(b + *p);
        *p += 4;
        if (count == 0xffffffff) {
          if (*p + 8 > len) {
            if (error) *error = _valueError(@"Truncated array", start);
            return NO;
          }
          count = ((uint64_t)r32(b + *p) << 32) | r32(b + *p + 4);
          *p += 8;
        }
        NSMutableArray *children = [NSMutableArray array];
        unsigned w = (*p < len && !(b[*p] & GSC_XREF)) ? _scalarWidth(b[*p]) : 0;
        if (count > 0 && w > 0) {
          /* Simple elements: one tag, then the bare numbers. */
          uint8_t et = b[(*p)++];
          if (count > (len - *p) / w) {
            if (error) *error = _valueError(@"Truncated array", start);
            return NO;
          }
          for (uint64_t i = 0; i < count; i++) {
            MGValue *e = [MGValue valueWithTag:et];
            _setScalar(e, et, b + *p, w);
            e.rawData = [NSData data];
            *p += w;
            [children addObject:e];
          }
        } else {
          for (uint64_t i = 0; i < count; i++) {
            if (!_readValue(b, len, p, children, error)) return NO;
          }
        }
        v.children = children;
        break;
      }
      default: {
        unsigned w = _scalarWidth(tag);
        if (w == 0 || *p + w > len) {
          if (error) *error = _valueError(w ? @"Truncated number"
                                            : @"Unknown tag", start);
          return NO;
        }
        _setScalar(v, tag, b + *p, w);
        *p += w;
        break;
      }
    }
  }
  v.rawData = [NSData dataWithBytes:b + start length:*p - start];
  [out addObject:v];
  return YES;
}

+ (NSArray *)parseValuesFromRawData:(NSData *)data error:(NSError **)error
{
  const uint8_t *b = [data bytes];
  unsigned len = (unsigned)[data length];
  unsigned p = 0;
  NSMutableArray *values = [NSMutableArray array];
  while (p < len) {
    if (!_readValue(b, len, &p, values, error)) return nil;
  }
  return values;
}

/* Flat parse fallback: finds objects via GSC_ID scanning */
- (void)_flatParse:(NSData *)data into:(MGArchive *)archive
{
  const uint8_t *b = [data bytes];
  unsigned len = (unsigned)[data length];
  unsigned p = strlen(PREFIX) + 36;
  unsigned first = 1;
  while (p < len) {
    uint8_t bt = b[p];
    if (bt != 0x30 && bt != 0x50 && bt != 0x70) { p++; continue; }
    if (!first) break;
    first = 0;
    uint8_t tag = b[p]; p++;
    uint32_t oid = 0;
    switch (tag & 0x60) {
      case 0x20: oid = b[p]; p += 1; break;
      case 0x40: oid = r16(b + p); p += 2; break;
      case 0x60: oid = r32(b + p); p += 4; break;
      default: break;
    }
    unsigned ce = p;
    NSString *cn = [self _readClsName:b len:len pos:p end:&ce];
    if (!cn) cn = @"(null)";
    p = ce;
    unsigned ds = p, de = len;
    MGArchiveObject *obj = [[MGArchiveObject alloc] init];
    obj.objectId = (int32_t)oid;
    obj.className = cn;
    obj.encodedValues = [NSMutableArray array];
    if (de > ds) {
      NSData *raw = [data subdataWithRange:NSMakeRange(ds, de - ds)];
      if ([raw length] > 0 && [raw length] < 5000) {
        NSError *pe = nil;
        NSArray *vals = [[self class] parseValuesFromRawData:raw error:&pe];
        if (vals) [obj.encodedValues addObjectsFromArray:vals];
      }
    }
    [archive.objects addObject:obj]; RELEASE(obj);
    break;
  }
}

- (NSString *)_readClsName:(const uint8_t *)b len:(unsigned)len pos:(unsigned)p end:(unsigned *)end
{
  if (p >= len || (b[p] & 0x1f) != 0x11) { *end = p; return nil; }
  NSString *fn = nil;
  while (p < len && (b[p] & 0x1f) == 0x11) {
    uint8_t tag = b[p]; p++;
    switch (tag & 0x60) {
      case 0x20: p += 1; break;
      case 0x40: p += 2; break;
      case 0x60: p += 4; break;
    }
    if (p + 2 > len) { *end = len; return nil; }
    uint16_t nl = (b[p]<<8)|b[p+1]; p += 2;
    if (p + nl + 4 > len) { *end = len; return nil; }
    char buf[nl + 1];
    memcpy(buf, b + p, nl); buf[nl] = '\0';
    p += nl + 4;
    if (!fn) fn = [NSString stringWithUTF8String:buf];
  }
  if (p < len && b[p] == 0) p++;
  *end = p;
  return fn;
}

/* Scan archive for GSC_CLASS entries and map unknown classes to NSObject.
 * Walks the byte stream skipping _GSC_ID tags and class hierarchies. */
- (void)_mapUnknownClasses:(NSData *)data unarchiver:(NSUnarchiver *)un
{
  const uint8_t *b = [data bytes];
  unsigned len = (unsigned)[data length];
  NSMutableSet *checked = [NSMutableSet set];
  unsigned p = strlen(PREFIX) + 36;
  while (p < len) {
    uint8_t t = b[p];
    if ((t & 0x1f) == 0x11) { /* GSC_CLASS tag */
      p++;
      unsigned xl = ((t & 0x60) == 0x20) ? 1 : ((t & 0x60) == 0x40) ? 2 : ((t & 0x60) == 0x60) ? 4 : 0;
      p += xl;
      if (p + 2 > len) break;
      unsigned nl = (b[p]<<8)|b[p+1]; p += 2;
      if (p + nl > len) break;
      char buf[nl + 1];
      memcpy(buf, b + p, nl); buf[nl] = '\0';
      p += nl + 4;
      NSString *cn = [NSString stringWithUTF8String:buf];
      if (cn && ![checked containsObject:cn]) {
        [checked addObject:cn];
        if (NSClassFromString(cn) == nil)
          [un decodeClassName:cn asClassName:@"NSObject"];
      }
      continue;
    }
    if ((t & 0x1f) == 0x10 && !(t & 0x80)) { /* GSC_ID without xref: skip class hierarchy */
      p++;
      unsigned xl = ((t & 0x60) == 0x20) ? 1 : ((t & 0x60) == 0x40) ? 2 : ((t & 0x60) == 0x60) ? 4 : 0;
      p += xl;
      while (p < len) {
        uint8_t ct = b[p];
        if ((ct & 0x1f) != 0x11) break;
        p++;
        unsigned cl = ((ct & 0x60) == 0x20) ? 1 : ((ct & 0x60) == 0x40) ? 2 : ((ct & 0x60) == 0x60) ? 4 : 0;
        p += cl;
        if (p + 2 > len) break;
        unsigned nl = (b[p]<<8)|b[p+1]; p += 2;
        if (p + nl > len) break;
        char buf[nl + 1];
        memcpy(buf, b + p, nl); buf[nl] = '\0';
        p += nl + 4;
        NSString *cn = [NSString stringWithUTF8String:buf];
        if (cn && ![checked containsObject:cn]) {
          [checked addObject:cn];
          if (NSClassFromString(cn) == nil)
            [un decodeClassName:cn asClassName:@"NSObject"];
        }
      }
      if (p < len && b[p] == 0) p++; /* GSC_NONE */
      continue;
    }
    p++;
  }
}

@end
