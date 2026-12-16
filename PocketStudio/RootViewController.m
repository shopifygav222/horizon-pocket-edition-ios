#import "RootViewController.h"
#import <dispatch/dispatch.h>
#import <spawn.h>
#import <sys/wait.h>
#import <fcntl.h>
#import <unistd.h>
#import <errno.h>
#import <string.h>
#import "StudioData.h"

@interface RootViewController ()
@property(nonatomic,strong) UITextView *editor, *console;
@property(nonatomic,strong) UIButton *buildButton, *shareButton;
@property(nonatomic,copy) NSString *work;
@end
@implementation RootViewController
- (NSString *)path:(NSString *)name { return [self.work stringByAppendingPathComponent:name]; }
- (UIButton *)button:(NSString *)text action:(SEL)action {
    UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:text forState:UIControlStateNormal];
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.title=@"Horizon Studio";
    self.overrideUserInterfaceStyle=UIUserInterfaceStyleDark;
    self.view.backgroundColor=[UIColor colorWithRed:0.035 green:0.055 blue:0.13 alpha:1]; self.view.tintColor=UIColor.systemCyanColor;
    self.work=[NSHomeDirectory() stringByAppendingPathComponent:@"Documents/vn.starling.studio"];
    NSError *error=nil;
    [[NSFileManager defaultManager] createDirectoryAtPath:self.work withIntermediateDirectories:YES attributes:nil error:&error];
    self.editor=[UITextView new]; self.console=[UITextView new];
    for (UITextView *v in @[self.editor,self.console]) {
        v.font=[UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular];
        v.backgroundColor=[UIColor colorWithRed:0.07 green:0.095 blue:0.17 alpha:1];
        v.textContainerInset=UIEdgeInsetsMake(12,10,12,10);
        v.autocorrectionType=UITextAutocorrectionTypeNo;
        v.autocapitalizationType=UITextAutocapitalizationTypeNone;
        v.smartQuotesType=UITextSmartQuotesTypeNo;
        v.smartDashesType=UITextSmartDashesTypeNo;
        v.keyboardDismissMode=UIScrollViewKeyboardDismissModeInteractive;
    }
    self.editor.text=[NSString stringWithContentsOfFile:[self path:@"main.m"] encoding:NSUTF8StringEncoding error:nil] ?: StudioSample;
    self.console.editable=NO;
    self.console.textColor=UIColor.systemMintColor;
    self.console.text=error.localizedDescription ?: @"main.m  /  Objective-C  ·  arm64\nSửa code rồi bấm Build IPA.";
    self.buildButton=[self button:@"▶ Build IPA" action:@selector(buildIPA)];
    self.shareButton=[self button:@"Xuất IPA" action:@selector(shareIPA)];
    self.shareButton.enabled=NO;
    UIStackView *bar=[[UIStackView alloc] initWithArrangedSubviews:@[[self button:@"Lưu" action:@selector(saveCode)],[self button:@".m" action:@selector(exportCode)],self.buildButton,self.shareButton,[self button:@"Ẩn phím" action:@selector(hideKeys)]]];
    bar.distribution=UIStackViewDistributionEqualSpacing;
    UIStackView *stack=[[UIStackView alloc] initWithArrangedSubviews:@[bar,self.editor,self.console]];
    stack.axis=UILayoutConstraintAxisVertical;stack.spacing=8;stack.translatesAutoresizingMaskIntoConstraints=NO;
    [self.view addSubview:stack];
    UILayoutGuide *g=self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[[stack.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:12],[stack.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-12],[stack.topAnchor constraintEqualToAnchor:g.topAnchor],[stack.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor],[bar.heightAnchor constraintEqualToConstant:44],[self.console.heightAnchor constraintEqualToAnchor:stack.heightAnchor multiplier:0.24]]];
}
- (void)hideKeys { [self.view endEditing:YES]; }
- (BOOL)writeSource {
    NSError *e=nil;
    BOOL ok=[self.editor.text writeToFile:[self path:@"main.m"] atomically:YES encoding:NSUTF8StringEncoding error:&e];
    self.console.text=ok ? @"Đã lưu main.m" : e.localizedDescription;
    return ok;
}
- (void)saveCode { if(self.buildButton.enabled) [self writeSource]; }
- (void)buildIPA {
    [self hideKeys]; if(![self writeSource]) return;
    self.editor.editable=NO; self.buildButton.enabled=NO; self.shareButton.enabled=NO;
    self.console.text=@"Đang biên dịch và liên kết…";
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
        NSString *log=[self path:@"build.log"];
        posix_spawn_file_actions_t a;
        int err=posix_spawn_file_actions_init(&a); BOOL initialized=err==0;
        if(!err) err=posix_spawn_file_actions_addopen(&a,1,log.fileSystemRepresentation,O_WRONLY|O_CREAT|O_TRUNC,0600);
        if(!err) err=posix_spawn_file_actions_adddup2(&a,1,2);
        pid_t pid=0;int status=0;
        char *argv[]={(char *)StudioPython.fileSystemRepresentation,"-I","-c",(char *)StudioBuilder.UTF8String,(char *)self.work.fileSystemRepresentation,(char *)StudioSDK.fileSystemRepresentation,NULL};
        char *env[]={"PATH=/usr/bin:/bin",NULL};
        if(!err) err=posix_spawn(&pid,argv[0],&a,NULL,argv,env);
        if(initialized) posix_spawn_file_actions_destroy(&a);
        if(!err) while(waitpid(pid,&status,0)<0){ if(errno!=EINTR){err=errno;break;} }
        NSString *message=err ? [NSString stringWithFormat:@"Không chạy được Python (%d): %s",err,strerror(err)] : [NSString stringWithContentsOfFile:log encoding:NSUTF8StringEncoding error:nil];
        BOOL ok=!err && WIFEXITED(status) && WEXITSTATUS(status)==0 && [[NSFileManager defaultManager] fileExistsAtPath:[self path:@"PocketDemo.ipa"]];
        dispatch_async(dispatch_get_main_queue(), ^{
            self.editor.editable=YES; self.buildButton.enabled=YES; self.shareButton.enabled=ok;
            self.console.text=message.length ? message : @"Không có log. Kiểm tra quyền chạy Python.";
        });
    });
}
- (void)exportCode {
    if(!self.buildButton.enabled || ![self writeSource]) return;
    UIActivityViewController *sheet=[[UIActivityViewController alloc] initWithActivityItems:@[[NSURL fileURLWithPath:[self path:@"main.m"]]] applicationActivities:nil];
    sheet.popoverPresentationController.sourceView=self.editor;
    [self presentViewController:sheet animated:YES completion:nil];
}
- (void)shareIPA {
    UIActivityViewController *sheet=[[UIActivityViewController alloc] initWithActivityItems:@[[NSURL fileURLWithPath:[self path:@"PocketDemo.ipa"]]] applicationActivities:nil];
    sheet.popoverPresentationController.sourceView=self.shareButton;
    [self presentViewController:sheet animated:YES completion:nil];
}
@end
