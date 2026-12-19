#import <UIKit/UIKit.h>
#import <notify.h>
#define Toggle "vn.lvc38.arena.toggle"
#define State "vn.lvc38.arena.state"
#ifdef MODULE
@interface LVCArenaControl : UIViewController
@end
@implementation LVCArenaControl
- (UIViewController *)contentViewController {return self;}
- (UIViewController *)backgroundViewController {return nil;}
- (BOOL)providesOwnPlatter{return NO;}
- (void)viewDidLoad {
    [super viewDidLoad];
    UIButton *b=[UIButton buttonWithType:UIButtonTypeCustom];b.frame=self.view.bounds;b.autoresizingMask=18;
    [b setTitle:@"arena.ai" forState:0];b.titleLabel.font=[UIFont boldSystemFontOfSize:13];
    [b addAction:[UIAction actionWithHandler:^(UIAction *a){notify_post(Toggle);}] forControlEvents:UIControlEventTouchUpInside];[self.view addSubview:b];
}
@end
#else
@interface LVCArenaWindow:UIWindow
@end
@implementation LVCArenaWindow
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e {
    UIView *v=[super hitTest:p withEvent:e];return v==self||v==self.rootViewController.view?nil:v;
}
@end
static LVCArenaWindow *overlay;
static UIButton *head;
@interface LVCArenaHost:UIViewController
@end
@implementation LVCArenaHost
- (void)drag:(UIPanGestureRecognizer *)g {
    CGPoint t=[g translationInView:self.view];[g setTranslation:CGPointZero inView:self.view];
    CGRect r=UIEdgeInsetsInsetRect(self.view.bounds,self.view.safeAreaInsets);CGFloat d=head.bounds.size.width/2;
    head.center=CGPointMake(MAX(d,MIN(r.size.width-d,head.center.x+t.x)),MAX(CGRectGetMinY(r)+d,MIN(CGRectGetMaxY(r)-d,head.center.y+t.y)));
}
- (void)hold:(UILongPressGestureRecognizer *)g {
    if(g.state!=UIGestureRecognizerStateBegan)return;
    UIView *old=[self.view viewWithTag:381];if(old){[old removeFromSuperview];return;}
    UIStackView *box=[UIStackView new];box.axis=UILayoutConstraintAxisVertical;box.tag=381;box.backgroundColor=[UIColor colorWithWhite:0.1 alpha:0.94];box.layer.cornerRadius=16;
    box.frame=CGRectMake((self.view.bounds.size.width-260)/2,head.center.y>210?head.center.y-162:head.center.y+50,260,108);
    for(int i=0;i<2;i++){
        UISlider *s=[UISlider new];s.minimumValue=i?0.2:44;s.maximumValue=i?1:88;s.value=i?head.alpha:head.bounds.size.width;
        s.minimumValueImage=[UIImage systemImageNamed:i?@"sun.min":@"circle"];s.maximumValueImage=[UIImage systemImageNamed:i?@"sun.max":@"circle.fill"];
        [s addAction:[UIAction actionWithHandler:^(UIAction *a){CGFloat v=[(UISlider *)a.sender value];if(i)head.alpha=v;else{head.bounds=CGRectMake(0,0,v,v);head.layer.cornerRadius=v/2;}[NSUserDefaults.standardUserDefaults setFloat:v forKey:i?@"LVCOpacity":@"LVCDiameter"];} ] forControlEvents:UIControlEventValueChanged];[box addArrangedSubview:s];
    }[self.view addSubview:box];
}
- (void)viewDidLoad {
    [super viewDidLoad];NSUserDefaults *p=NSUserDefaults.standardUserDefaults;CGFloat d=[p floatForKey:@"LVCDiameter"]?:56;
    head=[UIButton buttonWithType:UIButtonTypeCustom];head.frame=CGRectMake(self.view.bounds.size.width-d-8,150,d,d);head.alpha=[p floatForKey:@"LVCOpacity"]?:1;head.layer.cornerRadius=d/2;head.backgroundColor=UIColor.systemRedColor;
    [head setTitle:@"arena.ai" forState:0];head.titleLabel.font=[UIFont boldSystemFontOfSize:12];head.titleLabel.adjustsFontSizeToFitWidth=YES;
    [head addGestureRecognizer:[[UIPanGestureRecognizer alloc]initWithTarget:self action:@selector(drag:)]];
    [head addGestureRecognizer:[[UILongPressGestureRecognizer alloc]initWithTarget:self action:@selector(hold:)]];
    [head addAction:[UIAction actionWithHandler:^(UIAction *a){
        [[overlay viewWithTag:381] removeFromSuperview];
        [UIApplication.sharedApplication openURL:[NSURL URLWithString:@"reynard://open?url=https%3A%2F%2Farena.ai%2F"] options:@{} completionHandler:nil];
    }] forControlEvents:UIControlEventTouchUpInside];[self.view addSubview:head];
}
@end
static void update(void){
    BOOL enabled=[NSUserDefaults.standardUserDefaults boolForKey:@"LVCArenaOn"];
    if(enabled&&!overlay)for(UIScene *scene in UIApplication.sharedApplication.connectedScenes)if([scene isKindOfClass:UIWindowScene.class] && ((UIWindowScene *)scene).screen==UIScreen.mainScreen){
        overlay=[[LVCArenaWindow alloc]initWithWindowScene:(UIWindowScene *)scene];overlay.windowLevel=UIWindowLevelAlert+1;overlay.rootViewController=[LVCArenaHost new];break;
    }
    overlay.hidden=!enabled;
}
__attribute__((constructor))static void setup(void){dispatch_async(dispatch_get_main_queue(),^{
    [NSUserDefaults.standardUserDefaults registerDefaults:@{@"LVCArenaOn":@YES}];
    int token;notify_register_dispatch(Toggle,&token,dispatch_get_main_queue(),^(int t){NSUserDefaults *p=NSUserDefaults.standardUserDefaults;[p setBool:![p boolForKey:@"LVCArenaOn"] forKey:@"LVCArenaOn"];update();});
    [NSNotificationCenter.defaultCenter addObserverForName:UISceneDidActivateNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){update();}];update();
});}
#endif
