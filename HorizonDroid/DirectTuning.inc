// Direct03 local settings. No system-wide hooks or changes to other apps.
#import <CommonCrypto/CommonDigest.h>
#define HDPrefs NSUserDefaults.standardUserDefaults
static NSInteger HDdpi(void) { return [HDPrefs integerForKey:@"hd.dpi"] ?: 240; }
static NSInteger HDworkers(void) { return [HDPrefs integerForKey:@"hd.workers"] ?: 6; }
static NSString *HDsha(NSData *d) {
    unsigned char hash[CC_SHA1_DIGEST_LENGTH];
    CC_SHA1(d.bytes, (CC_LONG)d.length, hash);
    NSMutableString *s=[NSMutableString string];
    for (int i=0;i<CC_SHA1_DIGEST_LENGTH;i++) [s appendFormat:@"%02x",hash[i]];
    return s;
}
static BOOL HDvalid(NSString *s) {
    return [s isKindOfClass:NSString.class] && s.length==40 &&
        [s rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"].invertedSet].location==NSNotFound;
}
// Only called from background workers. Manifest and object hashes come from Mojang.
static NSData *HDread(NSURLSession *session, NSString *url, NSString *sha) {
    if (![url isKindOfClass:NSString.class]) return nil;
    NSURL *u=[NSURL URLWithString:url];
    if (![u.scheme isEqual:@"https"] || ![@[@"piston-meta.mojang.com",@"piston-data.mojang.com",@"launchermeta.mojang.com",@"resources.download.minecraft.net"] containsObject:u.host ?: @""]) return nil;
    dispatch_semaphore_t sem=dispatch_semaphore_create(0);
    __block NSData *result=nil;
    NSURLSessionDataTask *task=[session dataTaskWithURL:u completionHandler:^(NSData *data,NSURLResponse *resp,NSError *error){
        if (!error && [(NSHTTPURLResponse *)resp statusCode]==200 && data.length && (!sha || [HDsha(data) isEqual:sha])) result=data;
        dispatch_semaphore_signal(sem);
    }];
    [task resume];
    if (dispatch_semaphore_wait(sem,dispatch_time(DISPATCH_TIME_NOW,90LL*NSEC_PER_SEC))) { [task cancel];return nil; }
    return result;
}
static NSDictionary *HDjson(NSData *data) {
    id obj=data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    return [obj isKindOfClass:NSDictionary.class] ? obj : nil;
}
static NSDictionary *HDmetadata(NSURLSession *session, NSDictionary *entry) {
    if (![entry isKindOfClass:NSDictionary.class] || !HDvalid(entry[@"sha1"])) return nil;
    return HDjson(HDread(session,entry[@"url"],entry[@"sha1"]));
}
static void HDassets(Launcher *owner) {
    AoiApp *app=[AoiApp withPackage:@"com.movtery.zalithlauncher.v2"];
    if (!app || owner.runningPkg || owner.preparing) {
        [owner tell:@"Tài nguyên 26.3" what:@"Đóng Zalith trước khi nạp tài nguyên."];return;
    }
    NSString *base=[app.dir stringByAppendingPathComponent:@"media/0/Android/data/com.movtery.zalithlauncher.v2/files/.minecraft/assets/objects"];
    NSString *container=[app.dir stringByResolvingSymlinksInPath];
    if (![[base stringByResolvingSymlinksInPath] hasPrefix:[container stringByAppendingString:@"/"]]) {
        [owner tell:@"Assets" what:@"Đường dẫn không nằm trong dữ liệu Zalith."];return;
    }
    NSInteger limit=HDworkers();
    NSURLSessionConfiguration *cfg=NSURLSessionConfiguration.ephemeralSessionConfiguration;
    cfg.HTTPMaximumConnectionsPerHost=limit;cfg.timeoutIntervalForRequest=25;cfg.timeoutIntervalForResource=80;
    NSURLSession *session=[NSURLSession sessionWithConfiguration:cfg];
    NSOperationQueue *queue=[NSOperationQueue new];queue.maxConcurrentOperationCount=limit;
    NSProgress *progress=[NSProgress progressWithTotalUnitCount:1];
    UIAlertController *dialog=[UIAlertController alertControllerWithTitle:@"Minecraft 26.3 · Assets" message:@"Kiểm tra phiên bản từ Mojang…" preferredStyle:UIAlertControllerStyleAlert];
    [dialog addAction:[UIAlertAction actionWithTitle:@"Dừng" style:UIAlertActionStyleCancel handler:^(UIAlertAction *action){
        [progress cancel];[queue cancelAllOperations];[session invalidateAndCancel];
    }]];
    [owner presentViewController:dialog animated:YES completion:^{
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0), ^{
            NSDictionary *manifest=HDjson(HDread(session,@"https://piston-meta.mojang.com/mc/game/version_manifest_v2.json",nil));
            NSDictionary *version=nil;
            for (NSDictionary *v in manifest[@"versions"]) if ([v[@"id"] isEqual:@"26.3"]) {version=v;break;}
            NSDictionary *meta=HDmetadata(session,version);
            NSDictionary *objects=HDmetadata(session,meta[@"assetIndex"])[@"objects"];
            NSMutableSet *keys=[NSMutableSet set];
            if ([objects isKindOfClass:NSDictionary.class]) for (NSDictionary *row in objects.allValues)
                if (HDvalid(row[@"hash"])) [keys addObject:row[@"hash"]];
            NSUInteger count=keys.count;
            __block NSUInteger done=0,failed=0;
            for (NSString *hash in keys) {
                if (progress.cancelled) break;
                while (queue.operationCount>limit*3 && !progress.cancelled) [NSThread sleepForTimeInterval:0.04];
                [queue addOperationWithBlock:^{ @autoreleasepool {
                    if (progress.cancelled) return;
                    NSString *rel=[NSString stringWithFormat:@"%@/%@",[hash substringToIndex:2],hash];
                    NSString *path=[base stringByAppendingPathComponent:rel];
                    if (![[path stringByResolvingSymlinksInPath] hasPrefix:[container stringByAppendingString:@"/"]]) {
                        @synchronized(progress) { failed++;done++; } return;
                    }
                    NSData *old=[NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:nil];
                    BOOL ok=old && [HDsha(old) isEqual:hash];
                    if (!ok && !progress.cancelled) {
                        NSData *d=HDread(session,[@"https://resources.download.minecraft.net/" stringByAppendingString:rel],hash);
                        ok=d && !progress.cancelled && [NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:nil] && [d writeToFile:path atomically:YES];
                    }
                    @synchronized(progress) {
                        if (!ok) failed++;
                        NSUInteger n=++done;
                        if (n==1 || !(n%20)) dispatch_async(dispatch_get_main_queue(), ^{dialog.message=[NSString stringWithFormat:@"%lu / %lu · %ld luồng",(unsigned long)n,(unsigned long)count,(long)limit];});
                    }
                }}];
            }
            [queue waitUntilAllOperationsAreFinished];[session finishTasksAndInvalidate];
            dispatch_async(dispatch_get_main_queue(), ^{
                if (progress.cancelled) return;
                NSString *msg=count ? [NSString stringWithFormat:@"%lu/%lu tệp đúng SHA-1. Chạy lại để thử tệp lỗi. Vẫn cần cài game trong Zalith.",(unsigned long)(done-failed),(unsigned long)count] : (!manifest ? @"Không đọc được danh sách Mojang." : !version ? @"Mojang chưa liệt kê ID 26.3." : @"Không xác minh được chỉ mục assets.");
                [dialog dismissViewControllerAnimated:YES completion:^{[owner tell:@"Tài nguyên 26.3" what:msg];}];
            });
        });
    }];
}

@interface HDPanel : UITableViewController
@property(nonatomic,weak) Launcher *owner;
@end
@implementation HDPanel
- (void)viewDidLoad {
    [super viewDidLoad]; self.title=@"Direct03 · Hiệu năng";
    self.navigationItem.rightBarButtonItem=[[UIBarButtonItem alloc] initWithTitle:@"Xong" style:UIBarButtonItemStyleDone target:self action:@selector(closePanel)];
}
- (void)closePanel { [self dismissViewControllerAnimated:YES completion:nil]; }
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 3; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {return section==0 ? 3 : 2;}
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return @[@"Hiển thị",@"Tài nguyên máy",@"Minecraft Java 26.3"][section];
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return @[@"Chạm để đổi. Xoay máy trước khi mở Zalith. Thay đổi độ phân giải khi khởi động Android mới, không đổi kích thước phiên đang chạy.",@"Tắt làm nóng để tiết kiệm RAM chờ. Chế độ CPU chỉ dùng khi lỗi hình ảnh. Thoát hẳn rồi mở lại sau khi đổi GPU.",@"Chỉ nạp assets chính thức vào .minecraft mặc định, có thể tốn nhiều dữ liệu. Dùng Wi-Fi. Không thay tải thư viện, cài game và đăng nhập trong Zalith."][section];
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell=[[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    NSInteger i=ip.section*3+ip.row;
    NSInteger fps=[HDPrefs integerForKey:@"hd.fps"];
    cell.textLabel.text=@[@"Độ phân giải",@"Giới hạn hiển thị",@"Khung Android",@"Làm nóng Android",@"GPU Metal",@"",@"Luồng tải assets",@"Nạp assets 26.3"][i];
    cell.detailTextLabel.text=@[[NSString stringWithFormat:@"%ld%% · %ld dpi",(long)HDdpi()*100/320,(long)HDdpi()],fps ? [NSString stringWithFormat:@"%ld FPS",(long)fps] : @"Tự do",@[@"Theo máy",@"Ngang",@"Dọc"][[HDPrefs integerForKey:@"hd.layout"]],[HDPrefs boolForKey:@"hd.warm"] ? @"Bật" : @"Tắt",[HDPrefs boolForKey:@"hd.cpu"] ? @"Tắt" : @"Ưu tiên",@"",[NSString stringWithFormat:@"%ld",(long)HDworkers()],@"Mojang"][i];
    cell.accessoryType=UITableViewCellAccessoryDisclosureIndicator;return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)ip {
    NSInteger i=ip.section*3+ip.row;
    if (i==7) {
        Launcher *owner=self.owner;
        [self dismissViewControllerAnimated:YES completion:^{HDassets(owner);}];return;
    }
    NSString *key=@[@"hd.dpi",@"hd.fps",@"hd.layout",@"hd.warm",@"hd.cpu",@"",@"hd.workers"][i];
    NSArray *values=@[@[@160,@192,@240,@320],@[@0,@20,@30,@45,@60],@[@0,@1,@2],@[@0,@1],@[@0,@1],@[],@[@2,@4,@6,@8,@12]][i];
    NSInteger current=i==0 ? HDdpi() : i==6 ? HDworkers() : [HDPrefs integerForKey:key];
    NSUInteger n=[values indexOfObject:@(current)];
    [HDPrefs setObject:values[(n+1)%values.count] forKey:key];
    if (i==3 && current && self.owner.warmRunning && !self.owner.warmApp) aoi_android_warm_stop();
    [tableView reloadData];
}
@end
