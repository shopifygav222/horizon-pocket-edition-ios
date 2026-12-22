#import <Security/Security.h>
// Only the app in which the user configures AI can read this Keychain item.
static NSDictionary *lvcAccount(void) {
    return @{(__bridge id)kSecClass:(__bridge id)kSecClassGenericPassword,
             (__bridge id)kSecAttrService:@"vn.lvc38.luros.ai",
             (__bridge id)kSecAttrAccount:NSBundle.mainBundle.bundleIdentifier ?: @"Luros"};
}
static NSDictionary *lvcProfile(void) {
    NSMutableDictionary *query=lvcAccount().mutableCopy;
    query[(__bridge id)kSecReturnData]=@YES;
    CFTypeRef result=NULL;
    if(SecItemCopyMatching((__bridge CFDictionaryRef)query,&result)!=errSecSuccess)return nil;
    NSData *data=CFBridgingRelease(result);
    id profile=[NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    return [profile isKindOfClass:NSDictionary.class]?profile:nil;
}
static BOOL lvcSaveProfile(NSDictionary *profile) {
    NSDictionary *query=lvcAccount();
    NSData *data=[NSJSONSerialization dataWithJSONObject:profile options:0 error:NULL];
    if(!data)return NO;
    NSDictionary *fields=@{(__bridge id)kSecValueData:data,(__bridge id)kSecAttrAccessible:(__bridge id)kSecAttrAccessibleWhenUnlockedThisDeviceOnly};
    OSStatus code=SecItemUpdate((__bridge CFDictionaryRef)query,(__bridge CFDictionaryRef)fields);
    if(code==errSecItemNotFound){
        NSMutableDictionary *item=query.mutableCopy;
        [item addEntriesFromDictionary:fields];
        code=SecItemAdd((__bridge CFDictionaryRef)item,NULL);
    }
    return code==errSecSuccess;
}
@interface LVCArenaTransport:NSObject<NSURLSessionTaskDelegate>
@end
@implementation LVCArenaTransport
-(void)URLSession:(NSURLSession*)s task:(NSURLSessionTask*)t willPerformHTTPRedirection:(NSHTTPURLResponse*)r newRequest:(NSURLRequest*)request completionHandler:(void (^)(NSURLRequest *))finish {
    finish(nil);
}
@end
