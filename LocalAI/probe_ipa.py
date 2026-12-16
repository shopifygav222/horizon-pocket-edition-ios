"""Build an isolated UIKit app for testing a C++ worker and loopback on iOS."""
import os, plistlib, shutil, subprocess, tempfile, zipfile
from pathlib import Path

SOURCE = r'''#import <UIKit/UIKit.h>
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
    dispatch_async(dispatch_get_main_queue(), ^{ label.text = @"Horizon AI · Probe\n\nC++17 + thread OK\n127.0.0.1:8080 ready\n\nTest only · No model"; });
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
@interface Probe : UIResponder <UIApplicationDelegate>
@property(nonatomic,strong) UIWindow *window;
@property(nonatomic,strong) UILabel *label;
@end
@implementation Probe
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)opts {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    UIViewController *vc = [UIViewController new];
    self.label = [UILabel new]; self.label.numberOfLines = 0;
    self.label.textAlignment = NSTextAlignmentCenter;
    self.label.textColor = UIColor.systemMintColor; self.label.backgroundColor = UIColor.blackColor;
    self.label.text = @"Starting…"; vc.view = self.label;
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
        (app/'Info.plist').write_bytes(plistlib.dumps(dict(CFBundleIdentifier='vn.starling.horizonprobe',CFBundleName='HorizonProbe',CFBundleDisplayName='AI Probe',CFBundleExecutable='HorizonProbe',CFBundlePackageType='APPL',CFBundleShortVersionString='0.1',CFBundleVersion='1',MinimumOSVersion='16.0',UIDeviceFamily=[1],UILaunchScreen={},LSRequiresIPhoneOS=True,CFBundleSupportedPlatforms=['iPhoneOS'])))
        subprocess.run([clang,'--driver-mode=g++','-target','arm64-apple-ios16.0','-isysroot',root,'-std=c++17','-fobjc-arc','-fblocks','main.mm','-framework','UIKit','-framework','Foundation','-framework','CoreGraphics','-o','Payload/HorizonProbe.app/HorizonProbe'],cwd=work,env=env,check=True)
        ipa=work/'HorizonProbe.ipa'
        with zipfile.ZipFile(ipa,'w',zipfile.ZIP_DEFLATED) as z:
            for f in app.iterdir(): z.write(f,f.relative_to(work))
        ipa.replace('HorizonProbe.ipa')
    print('HorizonProbe.ipa · mở bằng TrollStore')


if __name__=='__main__': build()
