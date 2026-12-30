#import "CESCZip.h"
#import <zlib.h>

static void CESCAppendLE16(NSMutableData *d, uint16_t v) {
    unsigned char b[2] = {(unsigned char)(v & 0xFF), (unsigned char)((v >> 8) & 0xFF)};
    [d appendBytes:b length:2];
}

static void CESCAppendLE32(NSMutableData *d, uint32_t v) {
    unsigned char b[4] = {(unsigned char)(v & 0xFF), (unsigned char)((v >> 8) & 0xFF),
                          (unsigned char)((v >> 16) & 0xFF), (unsigned char)((v >> 24) & 0xFF)};
    [d appendBytes:b length:4];
}

@implementation CESCZip

+ (NSData *)zipWithEntries:(NSArray<NSDictionary *> *)entries {
    if (entries.count == 0) return nil;

    NSMutableData *out = [NSMutableData data];
    NSMutableData *central = [NSMutableData data];
    uint32_t offset = 0;
    uint16_t count = 0;

    for (NSDictionary *e in entries) {
        NSString *name = e[@"name"];
        NSData *data = e[@"data"];
        if (![name isKindOfClass:[NSString class]] || ![data isKindOfClass:[NSData class]]) continue;
        if (data.length == 0) continue;

        NSData *nameBytes = [name dataUsingEncoding:NSUTF8StringEncoding];
        uLong crc = crc32(0L, (const Bytef *)data.bytes, (uInt)data.length);

        // local file header
        uint32_t localOffset = offset;
        CESCAppendLE32(out, 0x04034b50);
        CESCAppendLE16(out, 20);          // version needed
        CESCAppendLE16(out, 0);           // flags
        CESCAppendLE16(out, 0);           // method: store
        CESCAppendLE16(out, 0);           // time
        CESCAppendLE16(out, 0x21);        // date (1980-01-01)
        CESCAppendLE32(out, (uint32_t)crc);
        CESCAppendLE32(out, (uint32_t)data.length);
        CESCAppendLE32(out, (uint32_t)data.length);
        CESCAppendLE16(out, (uint16_t)nameBytes.length);
        CESCAppendLE16(out, 0);
        [out appendData:nameBytes];
        [out appendData:data];
        offset = (uint32_t)out.length;

        // central directory record
        CESCAppendLE32(central, 0x02014b50);
        CESCAppendLE16(central, 20);      // version made by
        CESCAppendLE16(central, 20);      // version needed
        CESCAppendLE16(central, 0);       // flags
        CESCAppendLE16(central, 0);       // method
        CESCAppendLE16(central, 0);       // time
        CESCAppendLE16(central, 0x21);    // date
        CESCAppendLE32(central, (uint32_t)crc);
        CESCAppendLE32(central, (uint32_t)data.length);
        CESCAppendLE32(central, (uint32_t)data.length);
        CESCAppendLE16(central, (uint16_t)nameBytes.length);
        CESCAppendLE16(central, 0);       // extra len
        CESCAppendLE16(central, 0);       // comment len
        CESCAppendLE16(central, 0);       // disk
        CESCAppendLE16(central, 0);       // internal attrs
        CESCAppendLE32(central, 0);       // external attrs
        CESCAppendLE32(central, localOffset);
        [central appendData:nameBytes];
        count++;
    }

    if (count == 0) return nil;

    uint32_t cdOffset = (uint32_t)out.length;
    [out appendData:central];
    CESCAppendLE32(out, 0x06054b50);
    CESCAppendLE16(out, 0);
    CESCAppendLE16(out, 0);
    CESCAppendLE16(out, count);
    CESCAppendLE16(out, count);
    CESCAppendLE32(out, (uint32_t)central.length);
    CESCAppendLE32(out, cdOffset);
    CESCAppendLE16(out, 0);
    return out;
}

@end