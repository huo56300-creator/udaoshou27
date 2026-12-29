#import "CESCDevice.h"
#import <UIKit/UIKit.h>
#import <CommonCrypto/CommonDigest.h>
#import <sys/utsname.h>

static NSString *CESCSHA1(NSString *s) {
    NSData *d = [s dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char out[CC_SHA1_DIGEST_LENGTH];
    CC_SHA1(d.bytes, (CC_LONG)d.length, out);
    NSMutableString *hex = [NSMutableString stringWithCapacity:40];
    for (int i = 0; i < CC_SHA1_DIGEST_LENGTH; i++) {
        [hex appendFormat:@"%02x", out[i]];
    }
    return hex;
}

static NSString *CESCMachineCode(void) {
    struct utsname u;
    if (uname(&u) == 0) {
        return [NSString stringWithUTF8String:u.machine] ?: @"iPhone";
    }
    return @"iPhone";
}

@implementation CESCDevice

+ (instancetype)current {
    static CESCDevice *s = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [CESCDevice new]; });
    return s;
}

- (instancetype)init {
    if (self = [super init]) {
        NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
        NSString *uuid = [ud stringForKey:@"cesc_device_uuid"];
        if (uuid.length == 0) {
            uuid = [[[UIDevice currentDevice] identifierForVendor] UUIDString];
            if (uuid.length == 0) {
                uuid = [[NSUUID UUID].UUIDString stringByReplacingOccurrencesOfString:@"-" withString:@""];
            }
            [ud setObject:uuid forKey:@"cesc_device_uuid"];
            [ud synchronize];
        }
        _uuid = [uuid copy];

        NSString *code = CESCMachineCode();                       /* utsname.machine → iPhone13,2 */
        NSString *name = [[UIDevice currentDevice] name] ?: @"";   /* 用户自定义名，默认就是 "iPhone" */
        NSString *model = [[UIDevice currentDevice] model] ?: @"iPhone";

        /* 机型优先用硬件标识（iPhone13,2）；用户自定义名与 model 相同时不再拼接，
           否则会出现 "iPhone iPhone" 这种后台无法识别的值 */
        NSString *machine = code.length > 0 ? code : [NSString stringWithFormat:@"%@ %@", model, name];
        if (name.length > 0 && name.length < 24 && ![name isEqualToString:model] && ![name isEqualToString:code]) {
            machine = [NSString stringWithFormat:@"%@ (%@)", machine, name];
        }
        if (machine.length > 60) machine = [machine substringToIndex:60];
        _machine = [machine copy];

        NSString *os = [NSString stringWithFormat:@"iOS %@ (%@)",
                        [[UIDevice currentDevice] systemVersion], code];
        if (os.length > 31) os = [os substringToIndex:31];
        _os = [os copy];

        NSString *ver = @"";
        NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"([0-9]+(?:\\.[0-9]+)*)"
                                                                            options:0 error:nil];
        NSTextCheckingResult *mt = [re firstMatchInString:os options:0 range:NSMakeRange(0, os.length)];
        if (mt) ver = [os substringWithRange:mt.range];
        _osVersion = [ver copy];

        _soc = [code copy];

        NSString *seed = [NSString stringWithFormat:@"%@|%@|%@|%lu|%@",
                          code, model, [[UIDevice currentDevice] systemVersion],
                          (unsigned long)[[UIDevice currentDevice] userInterfaceIdiom], _uuid];
        NSString *h = CESCSHA1(seed);
        if (h.length > 63) h = [h substringToIndex:63];
        _bmh = [h copy];
    }
    return self;
}

@end