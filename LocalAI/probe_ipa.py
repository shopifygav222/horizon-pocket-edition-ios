"""Build an isolated UIKit app for testing a C++ worker and loopback on iOS."""
import os, plistlib, shutil, subprocess, tempfile, zipfile
from pathlib import Path

SOURCE = r'''#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#include <thread>
#include <vector>
#include <atomic>
#include <sys/socket.h>
#include <netinet/in.h>
#include <unistd.h>
#include <errno.h>
static std::atomic<bool> active(false);
static void serve(UILabel *label) {
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    sockaddr_in a = {};
    a.sin_len = sizeof(a); a.sin_family = AF_INET;
    a.sin_addr.s_addr = htonl(INADDR_LOOPBACK); a.sin_port = htons(8080);
    int one = 1;
    if (fd >= 0) setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
    if (fd < 0 || bind(fd,(sockaddr *)&a,sizeof(a)) || listen(fd, 2)) {
        int err = errno;
        if (fd >= 0) close(fd);
        dispatch_async(dispatch_get_main_queue(), ^{ label.text = [NSString stringWithFormat:@"C++ OK · socket error %d",err]; });
        active = false; return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{ label.text = @"● 127.0.0.1:8080 · Probe only"; });
    for (;;) {
        int c = accept(fd,nullptr,nullptr);
        if (c < 0) { if (errno == EINTR) continue; break; }
        timeval t = {2,0}; setsockopt(c,SOL_SOCKET,SO_RCVTIMEO,&t,sizeof(t));
        setsockopt(c,SOL_SOCKET,SO_NOSIGPIPE,&one,sizeof(one));
        std::vector<char> buf(2048);
        const char msg[] = "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nConnection: close\r\nContent-Length: 11\r\n\r\nHORIZON_OK\n";
        if (recv(c,buf.data(),buf.size(),0)>0) send(c,msg,sizeof(msg)-1,0);
        close(c);
    }
    close(fd); active = false;
}
@interface Room : UIViewController <UITextFieldDelegate, NSURLSessionTaskDelegate>
@property(nonatomic,strong) UILabel *status;
@property(nonatomic,strong) UITextView *feed;
@property(nonatomic,strong) UITextField *input;
@property(nonatomic,strong) UISegmentedControl *mode;
@property(nonatomic,strong) NSMutableArray *context;
@property(nonatomic,strong) NSURL *endpoint;
@property(nonatomic,copy) NSString *model,*token;
@property(nonatomic,strong) NSURLSessionDataTask *task;
@end
@implementation Room
- (void)line:(NSString *)who body:(NSString *)body {
    NSTextStorage *s=self.feed.textStorage;
    UIColor *color=[who isEqual:@"BẠN"] ? UIColor.systemMintColor : [UIColor colorWithRed:.74 green:.70 blue:1 alpha:1];
    [s appendAttributedString:[[NSAttributedString alloc] initWithString:[who stringByAppendingString:@"\n"] attributes:@{NSForegroundColorAttributeName:color,NSFontAttributeName:[UIFont boldSystemFontOfSize:12]}]];
    [s appendAttributedString:[[NSAttributedString alloc] initWithString:[body stringByAppendingString:@"\n\n"] attributes:@{NSForegroundColorAttributeName:UIColor.labelColor,NSFontAttributeName:[UIFont systemFontOfSize:16]}]];
    [self.feed scrollRangeToVisible:NSMakeRange(s.length-1,1)];
}
- (UIButton *)button:(NSString *)title action:(SEL)action {
    UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:title forState:UIControlStateNormal];
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];return b;
}
- (void)reset {
    [self.task cancel]; self.task=nil;self.context=[NSMutableArray array]; self.feed.text=@"";
    [self line:@"HORIZON · 0.2" body:@"Chào mày :)) Agent chạy lệnh offline, không có model cục bộ. Chat cần API riêng. Tin nhắn chỉ giữ trong phiên."];
}
- (void)changed {
    self.input.placeholder=self.mode.selectedSegmentIndex==0 ? @"Agent · /help" : @"Chat · gửi tới API đã chọn";
}
- (void)viewDidLoad {
    [super viewDidLoad];self.overrideUserInterfaceStyle=UIUserInterfaceStyleDark;
    self.view.backgroundColor=[UIColor colorWithRed:.05 green:.055 blue:.085 alpha:1];self.view.tintColor=UIColor.systemMintColor;
    UILabel *title=[UILabel new];title.text=@"Horizon AI";title.font=[UIFont boldSystemFontOfSize:25];
    UIStackView *top=[[UIStackView alloc] initWithArrangedSubviews:@[title,[self button:@"API" action:@selector(configure)],[self button:@"Mới" action:@selector(reset)]]];top.spacing=16;
    self.status=[UILabel new];self.status.text=@"Khởi động…";self.status.font=[UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightMedium];self.status.textColor=UIColor.systemMintColor;
    self.mode=[[UISegmentedControl alloc] initWithItems:@[@"Agent · Offline",@"Chat · API"]];self.mode.selectedSegmentIndex=0;
    [self.mode addTarget:self action:@selector(changed) forControlEvents:UIControlEventValueChanged];
    self.feed=[UITextView new];self.feed.editable=NO;self.feed.keyboardDismissMode=UIScrollViewKeyboardDismissModeInteractive;
    self.feed.backgroundColor=[UIColor colorWithWhite:1 alpha:.045];self.feed.layer.cornerRadius=18;self.feed.textContainerInset=UIEdgeInsetsMake(18,12,14,12);
    UIStackView *actions=[[UIStackView alloc] initWithArrangedSubviews:@[[self button:@"Máy" action:@selector(device)],[self button:@"Server" action:@selector(server)],[self button:@"Ghi chú" action:@selector(notes)],[self button:@"Trợ giúp" action:@selector(help)]]];actions.distribution=UIStackViewDistributionFillEqually;
    self.input=[UITextField new];self.input.delegate=self;self.input.borderStyle=UITextBorderStyleRoundedRect;self.input.autocorrectionType=UITextAutocorrectionTypeNo;self.input.autocapitalizationType=UITextAutocapitalizationTypeNone;self.input.returnKeyType=UIReturnKeySend;
    [self.input setContentCompressionResistancePriority:250 forAxis:UILayoutConstraintAxisHorizontal];
    UIStackView *row=[[UIStackView alloc] initWithArrangedSubviews:@[self.input,[self button:@"Gửi ↑" action:@selector(sendMessage)]]];row.spacing=12;
    UIStackView *stack=[[UIStackView alloc] initWithArrangedSubviews:@[top,self.status,self.mode,self.feed,actions,row]];stack.axis=UILayoutConstraintAxisVertical;stack.spacing=10;stack.translatesAutoresizingMaskIntoConstraints=NO;[self.view addSubview:stack];
    UILayoutGuide *g=self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[[stack.topAnchor constraintEqualToAnchor:g.topAnchor constant:8],[stack.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:16],[stack.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-16],[stack.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor constant:-8],[row.heightAnchor constraintEqualToConstant:44],[actions.heightAnchor constraintEqualToConstant:36],[top.heightAnchor constraintEqualToConstant:40],[self.mode.heightAnchor constraintEqualToConstant:34]]];
    [self changed];[self reset];
}
- (void)device {
    NSProcessInfo *p=NSProcessInfo.processInfo;
    NSNumber *space=[[NSFileManager defaultManager] attributesOfFileSystemForPath:NSHomeDirectory() error:nullptr][NSFileSystemFreeSize];
    [self line:@"AGENT · MÁY" body:[NSString stringWithFormat:@"iOS %@ · %lu CPU\nRAM vật lý %.1f GiB · Trống đĩa %.1f GiB\nNhiệt: %@",UIDevice.currentDevice.systemVersion,(unsigned long)p.activeProcessorCount,p.physicalMemory/1073741824.,space.doubleValue/1073741824.,@[@"Bình thường",@"Ấm",@"Nóng",@"Rất nóng"][p.thermalState]]];
}
- (void)server { [self line:@"AGENT · SERVER" body:[self.status.text stringByAppendingString:@"\nCổng thử nghiệm chỉ trả HORIZON_OK, chưa chạy AI."]]; }
- (void)notes { [self line:@"AGENT · GHI CHÚ" body:[NSUserDefaults.standardUserDefaults stringForKey:@"note"] ?: @"Gõ /note nội dung để lưu một ghi chú trên máy. Không lưu bí mật."]; }
- (void)help { [self line:@"AGENT · LỆNH" body:@"/device · thông tin máy\n/server · trạng thái probe\n/note nội dung · thay ghi chú\n/note · đọc lại\n/forget · xóa ghi chú\n/time · giờ địa phương\nMới xóa chat, giữ ghi chú. API → Ngắt để xóa khóa trong phiên."]; }
- (void)configure {
    UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Chat Completions" message:@"Chỉ dùng máy chủ HTTPS tin cậy. Chat gửi tin nhắn và tối đa 4 lượt trước tới máy chủ này, có thể mất phí. Không nhập cookie hay token đăng nhập Luros." preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *f){f.placeholder=@"https://…/v1/chat/completions"; f.text=self.endpoint.absoluteString; f.keyboardType=UIKeyboardTypeURL;f.autocapitalizationType=UITextAutocapitalizationTypeNone;}];
    [a addTextFieldWithConfigurationHandler:^(UITextField *f){f.placeholder=@"Model ID";f.text=self.model;f.autocapitalizationType=UITextAutocapitalizationTypeNone;}];
    [a addTextFieldWithConfigurationHandler:^(UITextField *f){f.placeholder=@"API key · chỉ trong RAM";f.secureTextEntry=YES;}];
    [a addAction:[UIAlertAction actionWithTitle:@"Dùng trong phiên" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){
        NSURL *url=[NSURL URLWithString:a.textFields[0].text];
        if (![url.scheme.lowercaseString isEqual:@"https"] || !url.host.length || url.user || url.password || url.query || url.fragment || ![url.path hasSuffix:@"/chat/completions"] || !a.textFields[1].text.length || !a.textFields[2].text.length) { [self line:@"API" body:@"Kiểm tra URL HTTPS đầy đủ, model và API key."];return; }
        [self reset];self.endpoint=url;self.model=a.textFields[1].text;self.token=a.textFields[2].text;
        self.mode.selectedSegmentIndex=1;[self changed];[self line:@"CHAT" body:url.host];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Ngắt" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x){self.token=nil;self.endpoint=nil;self.model=nil;[self reset];self.mode.selectedSegmentIndex=0;[self changed];}]];
    [a addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];[self presentViewController:a animated:YES completion:nil];
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURLRequest *))completion { completion(nil); }
- (void)chat:(NSString *)text {
    NSDictionary *user=@{@"role":@"user",@"content":text};
    NSMutableURLRequest *r=[NSMutableURLRequest requestWithURL:self.endpoint];r.HTTPMethod=@"POST";r.timeoutInterval=60;
    [r setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [r setValue:[@"Bearer " stringByAppendingString:self.token] forHTTPHeaderField:@"Authorization"];
    r.HTTPBody=[NSJSONSerialization dataWithJSONObject:@{@"model":self.model,@"messages":[self.context arrayByAddingObject:user],@"stream":@NO} options:0 error:nullptr];
    NSURLSession *s=[NSURLSession sessionWithConfiguration:NSURLSessionConfiguration.ephemeralSessionConfiguration delegate:self delegateQueue:NSOperationQueue.mainQueue];
    __block __weak NSURLSessionDataTask *current=nil;
    self.task=[s dataTaskWithRequest:r completionHandler:^(NSData *d, NSURLResponse *resp, NSError *err){
        if (!current || current!=self.task) return;
        self.task=nil;NSInteger code=((NSHTTPURLResponse *)resp).statusCode;
        id obj=d.length && d.length<1048576 ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nullptr] : nil;
        id choices=[obj isKindOfClass:NSDictionary.class]?obj[@"choices"]:nil;
        id first=[choices isKindOfClass:NSArray.class]?[choices firstObject]:nil;
        id msg=[first isKindOfClass:NSDictionary.class]?first[@"message"]:nil;
        id answer=[msg isKindOfClass:NSDictionary.class]?msg[@"content"]:nil;
        if (err || code!=200 || ![answer isKindOfClass:NSString.class] || ![answer length]) { [self line:@"CHAT" body:err.localizedDescription ?: [NSString stringWithFormat:@"HTTP %ld · Không đọc được phản hồi",(long)code]];return; }
        [self.context addObjectsFromArray:@[user,@{@"role":@"assistant",@"content":answer}]];
        if (self.context.count>8) [self.context removeObjectsInRange:NSMakeRange(0,2)];
        [self line:self.model body:answer];
    }];current=self.task;[self.task resume];[s finishTasksAndInvalidate];
}
- (BOOL)textFieldShouldReturn:(UITextField *)field { [self sendMessage];return NO; }
- (void)sendMessage {
    NSString *t=[self.input.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!t.length) return;
    if (t.length>4096) { [self line:@"HORIZON" body:@"Tối đa 4096 ký tự."]; return; }
    BOOL online=self.mode.selectedSegmentIndex==1;
    if (online && !self.endpoint) { [self configure];return; }
    if (online && self.task) { [self line:@"CHAT" body:@"Đang chờ trả lời…"];return; }
    self.input.text=@"";[self line:@"BẠN" body:t];
    if (online) { [self chat:t];return; }
    NSString *q=t.lowercaseString;
    if ([q hasPrefix:@"/note "]) { [NSUserDefaults.standardUserDefaults setObject:[t substringFromIndex:6] forKey:@"note"];[self line:@"AGENT" body:@"Đã lưu trên máy."]; }
    else if ([q isEqual:@"/forget"]) { [NSUserDefaults.standardUserDefaults removeObjectForKey:@"note"];[self line:@"AGENT" body:@"Đã xóa ghi chú."]; }
    else if ([q isEqual:@"/note"] || [q containsString:@"ghi chú"]) [self notes];
    else if ([q containsString:@"server"]) [self server];
    else if ([q containsString:@"máy"] || [q containsString:@"ram"] || [q isEqual:@"/device"]) [self device];
    else if ([q isEqual:@"/time"] || [q containsString:@"mấy giờ"]) [self line:@"AGENT" body:[NSDateFormatter localizedStringFromDate:NSDate.date dateStyle:NSDateFormatterMediumStyle timeStyle:NSDateFormatterShortStyle]];
    else [self help];
}
@end
@interface Probe : UIResponder <UIApplicationDelegate>
@property(nonatomic,strong) UIWindow *window;
@property(nonatomic,strong) UILabel *label;
@end
@implementation Probe
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)opts {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    Room *vc = [Room new];
    [vc loadViewIfNeeded]; self.label = vc.status;
    self.window.rootViewController = vc; [self.window makeKeyAndVisible]; return YES;
}
- (void)applicationDidBecomeActive:(UIApplication *)app {
    if (!active.exchange(true)) std::thread(serve,self.label).detach();
}
@end
int main(int argc,char **argv) { @autoreleasepool { return UIApplicationMain(argc,argv,nil,NSStringFromClass(Probe.class)); } }
'''


def build():
    clang = os.getenv('STUDIO_CLANG') or shutil.which('clang')
    sdk = sorted(p for p in Path.cwd().parent.parent.joinpath('SDKs').glob('iphoneos*') if (p/'usr/include/c++/v1/vector').is_file())
    if not clang or not sdk:
        raise SystemExit('Cần clang và SDK trong Luros Projects')
    root = str(sdk[-1])
    if root.startswith('/rootfs/'): root = root[7:]
    env = dict(os.environ, SDKROOT=root, PATH=str(Path(clang).parent)+':'+os.environ['PATH'])
    for k in ('CPATH','LIBRARY_PATH','C_INCLUDE_PATH','CPLUS_INCLUDE_PATH','OBJC_INCLUDE_PATH','DEVELOPER_DIR'):
        env.pop(k,None)
    with tempfile.TemporaryDirectory(dir='.') as tmp:
        work=Path(tmp)
        app=work/'Payload/HorizonProbe.app'
        app.mkdir(parents=True)
        (work/'main.mm').write_text(SOURCE)
        (app/'Info.plist').write_bytes(plistlib.dumps(dict(CFBundleIdentifier='vn.starling.horizonprobe',CFBundleName='HorizonProbe',CFBundleDisplayName='Horizon AI',CFBundleExecutable='HorizonProbe',CFBundlePackageType='APPL',CFBundleShortVersionString='0.2',CFBundleVersion='2',MinimumOSVersion='16.0',UIDeviceFamily=[1],UILaunchScreen={},LSRequiresIPhoneOS=True,CFBundleSupportedPlatforms=['iPhoneOS'])))
        result=subprocess.run([clang,'--driver-mode=g++','-target','arm64-apple-ios16.0','-isysroot',root,'-std=c++17','-fobjc-arc','-fblocks','main.mm','-framework','UIKit','-framework','Foundation','-framework','CoreGraphics','-framework','QuartzCore','-o','Payload/HorizonProbe.app/HorizonProbe'],cwd=work,env=env,stdout=subprocess.PIPE,stderr=subprocess.STDOUT)
        Path('probe-build.log').write_bytes(result.stdout)
        if result.returncode:
            lines=result.stdout.decode(errors='replace').splitlines()
            errors=[line for line in lines if 'error:' in line or 'undefined symbol' in line.lower()]
            print('\n'.join(errors[:8] or lines[-12:]))
            raise SystemExit('Build lỗi · gửi các dòng trên. Chi tiết: probe-build.log')
        ipa=work/'HorizonProbe.ipa'
        with zipfile.ZipFile(ipa,'w',zipfile.ZIP_DEFLATED) as z:
            for f in app.iterdir(): z.write(f,f.relative_to(work))
        ipa.replace('HorizonProbe.ipa')
    print('HorizonProbe.ipa · mở bằng TrollStore')


if __name__=='__main__': build()
