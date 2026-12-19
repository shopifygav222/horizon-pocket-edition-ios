#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>

static NSString *const ABPosition = @"vn.lvc38.ArenaBubble.position";
static NSString *const ABHome = @"https://arena.ai/";
static BOOL ABArena(NSURL *url) {
    NSString *host = url.host.lowercaseString;
    return [url.scheme.lowercaseString isEqualToString:@"https"] &&
        ([host isEqualToString:@"arena.ai"] || [host hasSuffix:@".arena.ai"]) &&
        (!url.port || url.port.integerValue == 443);
}

// A transparent container, not another key window. Browser gestures outside
// the visible controls still reach Gecko, even while the panel is expanded.
@interface LVCBubble : UIView <WKNavigationDelegate>
@property(nonatomic,strong) UIButton *head;
@property(nonatomic,strong) UIView *panel;
@property(nonatomic,strong) UILabel *title;
@property(nonatomic,strong) UIStackView *bar;
@property(nonatomic,strong) WKWebView *web;
@property(nonatomic) CGFloat fraction;
@property(nonatomic) BOOL left,dragging;
@property(nonatomic) CGPoint start;
@property(nonatomic) CGRect keyboard;
@end
@implementation LVCBubble
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e {
    UIView *hit=[super hitTest:p withEvent:e];
    return hit==self ? nil : hit;
}
- (UIButton *)button:(NSString *)symbol label:(NSString *)label action:(SEL)action {
    UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];
    b.tintColor=UIColor.whiteColor;
    [b setImage:[UIImage systemImageNamed:symbol] forState:UIControlStateNormal];
    b.accessibilityLabel=label;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self=[super initWithFrame:frame])) return nil;
    self.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    NSDictionary *pos=[NSUserDefaults.standardUserDefaults dictionaryForKey:ABPosition];
    _left=[pos[@"left"] boolValue]; _fraction=pos ? [pos[@"y"] doubleValue] : 0.56;
    _panel=[UIView new]; _panel.hidden=YES; _panel.clipsToBounds=YES;
    _panel.layer.cornerRadius=20; _panel.backgroundColor=[UIColor colorWithWhite:0.09 alpha:1];
    _panel.layer.borderColor=[UIColor colorWithWhite:0.35 alpha:1].CGColor; _panel.layer.borderWidth=1;
    [self addSubview:_panel];
    _title=[UILabel new]; _title.textColor=UIColor.whiteColor; _title.font=[UIFont boldSystemFontOfSize:15];
    [_panel addSubview:_title];
    _bar=[[UIStackView alloc] initWithArrangedSubviews:@[
        [self button:@"arrow.clockwise" label:@"Tải lại" action:@selector(reloadPage)],
        [self button:@"safari" label:@"Mở trong thẻ Reynard" action:@selector(openTab)],
        [self button:@"minus" label:@"Thu gọn" action:@selector(collapse)],
        [self button:@"xmark" label:@"Đóng và giải phóng bộ nhớ" action:@selector(discard)]]];
    _bar.distribution=UIStackViewDistributionFillEqually; [_panel addSubview:_bar];
    _head=[self button:@"bubble.left.and.bubble.right.fill" label:@"Mở Arena.ai" action:@selector(expand)];
    _head.bounds=CGRectMake(0,0,52,52); _head.layer.cornerRadius=26;
    _head.backgroundColor=[UIColor colorWithRed:0.87 green:0.12 blue:0.2 alpha:1];
    _head.layer.shadowOpacity=0.36; _head.layer.shadowRadius=6; _head.layer.shadowOffset=CGSizeMake(0,3);
    [_head addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(pan:)]];
    [self addSubview:_head];
    NSNotificationCenter *nc=NSNotificationCenter.defaultCenter;
    [nc addObserver:self selector:@selector(keyboardChanged:) name:UIKeyboardWillChangeFrameNotification object:nil];
    [nc addObserver:self selector:@selector(keyboardChanged:) name:UIKeyboardWillHideNotification object:nil];
    [nc addObserver:self selector:@selector(pressure:) name:UIApplicationDidReceiveMemoryWarningNotification object:nil];
    [nc addObserver:self selector:@selector(background:) name:UIApplicationDidEnterBackgroundNotification object:nil];
    return self;
}
- (void)keyboardChanged:(NSNotification *)note {
    _keyboard=[note.name isEqual:UIKeyboardWillHideNotification] ? CGRectZero : [note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    [self setNeedsLayout];
}
- (CGRect)room {
    CGRect r=CGRectInset(UIEdgeInsetsInsetRect(self.bounds,self.safeAreaInsets),8,8);
    if (!CGRectIsEmpty(_keyboard) && self.window) {
        CGRect k=[self convertRect:_keyboard fromCoordinateSpace:self.window.screen.coordinateSpace];
        if (CGRectIntersectsRect(k,r) && CGRectGetMaxY(k)>=CGRectGetMaxY(r))
            r.size.height=MAX(52,CGRectGetMinY(k)-CGRectGetMinY(r)-6);
    }
    return r;
}
- (void)layoutSubviews {
    [super layoutSubviews]; CGRect r=self.room;
    if (!_dragging) _head.center=CGPointMake(_left?CGRectGetMinX(r)+26:CGRectGetMaxX(r)-26,CGRectGetMinY(r)+26+_fraction*MAX(0,r.size.height-52));
    if (_panel.hidden) return;
    CGFloat w=MIN(410,r.size.width),h=MIN(620,r.size.height);
    _panel.frame=CGRectMake(_left?CGRectGetMinX(r):CGRectGetMaxX(r)-w,MAX(CGRectGetMinY(r),MIN(CGRectGetMaxY(r)-h,_head.center.y-h/2)),w,h);
    _title.frame=CGRectMake(14,0,MAX(0,w-194),44); _bar.frame=CGRectMake(w-176,0,176,44);
    _web.frame=CGRectMake(0,44,w,MAX(0,h-44));
}
- (void)pan:(UIPanGestureRecognizer *)g {
    if (g.state==UIGestureRecognizerStateBegan) { _dragging=YES; _start=_head.center; }
    CGPoint t=[g translationInView:self]; CGRect r=CGRectInset(self.room,26,26);
    _head.center=CGPointMake(MAX(CGRectGetMinX(r),MIN(CGRectGetMaxX(r),_start.x+t.x)),MAX(CGRectGetMinY(r),MIN(CGRectGetMaxY(r),_start.y+t.y)));
    if(g.state==UIGestureRecognizerStateEnded || g.state==UIGestureRecognizerStateCancelled){
        _dragging=NO; _left=_head.center.x<CGRectGetMidX(r);
        _fraction=(_head.center.y-CGRectGetMinY(r))/MAX(1,r.size.height);
        [NSUserDefaults.standardUserDefaults setObject:@{@"left":@(_left),@"y":@(_fraction)} forKey:ABPosition];
        [self setNeedsLayout]; [UIView animateWithDuration:0.2 animations:^{[self layoutIfNeeded];}];
    }
}
- (void)expand {
    [self.window endEditing:YES]; _head.hidden=YES; _panel.hidden=NO;
    if (!_web) {
        _web=[[WKWebView alloc] initWithFrame:CGRectZero configuration:[WKWebViewConfiguration new]];
        _web.navigationDelegate=self; _web.allowsBackForwardNavigationGestures=YES;
        [_panel addSubview:_web]; [self reloadPage];
    }
    [self setNeedsLayout];
}
- (void)reloadPage {
    _title.text=@"Đang tải…";
    if (ABArena(_web.URL)) [_web reload];
    else [_web loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:ABHome]]];
}
- (void)collapse { [_web endEditing:YES]; _panel.hidden=YES; _head.hidden=NO; }
- (void)discard { [self collapse]; _web.navigationDelegate=nil; [_web stopLoading]; [_web removeFromSuperview]; _web=nil; }
- (void)pressure:(NSNotification *)n { if (_panel.hidden) [self discard]; }
- (void)background:(NSNotification *)n { [self collapse]; }
- (void)openTab {
    NSURLComponents *c=[NSURLComponents componentsWithString:@"reynard://open"];
    c.queryItems=@[[NSURLQueryItem queryItemWithName:@"url" value:ABArena(_web.URL)?_web.URL.absoluteString:ABHome]];
    [UIApplication.sharedApplication openURL:c.URL options:@{} completionHandler:^(BOOL ok){
        if(ok) [self discard]; else self.title.text=@"Không mở được";
    }];
}
- (void)webView:(WKWebView *)web decidePolicyForNavigationAction:(WKNavigationAction *)a decisionHandler:(void (^)(WKNavigationActionPolicy))reply {
    BOOL top=!a.targetFrame || a.targetFrame.mainFrame;
    if(top && !ABArena(a.request.URL)){_title.text=@"Dùng Reynard ↗"; reply(WKNavigationActionPolicyCancel); return;}
    if(!a.targetFrame){reply(WKNavigationActionPolicyCancel);[web loadRequest:a.request];return;}
    reply(WKNavigationActionPolicyAllow);
}
- (void)webView:(WKWebView *)web didFinishNavigation:(WKNavigation *)nav { _title.text=@"arena.ai"; }
- (void)webView:(WKWebView *)web didFailProvisionalNavigation:(WKNavigation *)nav withError:(NSError *)err {if(err.code!=NSURLErrorCancelled)_title.text=@"Lỗi tải trang";}
- (void)webViewWebContentProcessDidTerminate:(WKWebView *)web { _title.text=@"Cần tải lại"; }
@end

static void ABShow(UIWindow *window){
    if(!window.isKeyWindow || window.windowLevel!=UIWindowLevelNormal || !window.rootViewController) return;
    for(UIView *v in window.subviews) if([v isKindOfClass:LVCBubble.class]){[window bringSubviewToFront:v];return;}
    [window addSubview:[[LVCBubble alloc] initWithFrame:window.bounds]];
}
__attribute__((constructor)) static void ABInit(void){
    dispatch_async(dispatch_get_main_queue(), ^{
        if(![NSBundle.mainBundle.executableURL.lastPathComponent isEqualToString:@"Reynard"])return;
        NSNotificationCenter *nc=NSNotificationCenter.defaultCenter;
        [nc addObserverForName:UIWindowDidBecomeKeyNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){ABShow(n.object);}];
        void (^refresh)(NSNotification *)=^(NSNotification *n){
            for(UIScene *s in UIApplication.sharedApplication.connectedScenes)
                if([s isKindOfClass:UIWindowScene.class]) ABShow(((UIWindowScene *)s).keyWindow);
        };
        [nc addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:refresh];
        refresh(nil);
    });
}
