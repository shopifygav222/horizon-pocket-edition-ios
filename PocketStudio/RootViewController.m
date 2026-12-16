#import "RootViewController.h"
#import "StudioData.h"
#import <dispatch/dispatch.h>
#import <errno.h>
#import <fcntl.h>
#import <spawn.h>
#import <string.h>
#import <sys/wait.h>
#import <unistd.h>

@interface RootViewController () <NSURLSessionTaskDelegate, UITextViewDelegate, UITableViewDataSource>
@property(nonatomic, strong) UIView *chat, *tools;
@property(nonatomic, strong) UITableView *history;
@property(nonatomic, strong) NSMutableArray *lines;
@property(nonatomic, strong) UILabel *hint;
@property(nonatomic, strong) NSLayoutConstraint *promptHeight;
@property(nonatomic, strong) UITextView *prompt;
@property(nonatomic, strong) UISegmentedControl *tabs;
@property(nonatomic, strong) UIButton *model, *send;
@property(nonatomic, copy) NSString *endpoint, *key, *engine;
@property(nonatomic, strong) NSMutableArray *messages;
@property(nonatomic, strong) NSMutableDictionary *skills;
@property(nonatomic) BOOL busy;

@property(nonatomic, strong) UITextView *editor, *console;
@property(nonatomic, strong) UIButton *buildButton, *shareButton;
@property(nonatomic, copy) NSString *work;
@end
@implementation RootViewController
- (NSString *)path:(NSString *)name {
  return [self.work stringByAppendingPathComponent:name];
}
- (UIButton *)button:(NSString *)text action:(SEL)action {
  UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
  [b setTitle:text forState:UIControlStateNormal];
  [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
  return b;
}
- (void)viewDidLoad {
  [super viewDidLoad];
  self.title = @"Horizon Studio";
  self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
  self.view.backgroundColor = [UIColor colorWithRed:0.051 green:0.051 blue:0.066 alpha:1];
  self.view.tintColor = [UIColor colorWithRed:.73 green:.69 blue:1 alpha:1];
  self.navigationController.navigationBar.tintColor = UIColor.labelColor;
  self.work = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/vn.starling.studio"];
  NSError *error = nil;
  [[NSFileManager defaultManager] createDirectoryAtPath:self.work
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:&error];
  self.editor = [UITextView new];
  self.console = [UITextView new];
  for (UITextView *v in @[ self.editor, self.console ]) {
    v.font = [UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightRegular];
    v.backgroundColor = [UIColor colorWithRed:0.095 green:0.095 blue:0.12 alpha:1];
    v.textContainerInset = UIEdgeInsetsMake(12, 10, 12, 10);
    v.autocorrectionType = UITextAutocorrectionTypeNo;
    v.autocapitalizationType = UITextAutocapitalizationTypeNone;
    v.smartQuotesType = UITextSmartQuotesTypeNo;
    v.smartDashesType = UITextSmartDashesTypeNo;
    v.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
  }
  self.editor.text = [NSString stringWithContentsOfFile:[self path:@"main.m"]
                                               encoding:NSUTF8StringEncoding
                                                  error:nil]
                         ?: StudioSample;
  self.console.editable = NO;
  self.console.textColor = UIColor.systemMintColor;
  self.console.text =
      error.localizedDescription ?: @"main.m  /  Objective-C  ·  arm64\nSửa code rồi bấm Build IPA.";
  self.buildButton = [self button:@"▶ Build IPA" action:@selector(buildIPA)];
  self.shareButton = [self button:@"Xuất IPA" action:@selector(shareIPA)];
  self.shareButton.enabled = NO;
  UIStackView *bar = [[UIStackView alloc] initWithArrangedSubviews:@[
    [self button:@"Lưu" action:@selector(saveCode)], [self button:@".m" action:@selector(exportCode)],
    self.buildButton, self.shareButton, [self button:@"Ẩn phím" action:@selector(hideKeys)]
  ]];
  bar.distribution = UIStackViewDistributionEqualSpacing;
  self.tools = bar;
  self.editor.delegate = self;
  self.editor.layer.cornerRadius = 14;
  self.console.layer.cornerRadius = 14;
  self.editor.textColor = UIColor.labelColor;
  self.tabs = [[UISegmentedControl alloc] initWithItems:@[ @"Chat", @"main.m", @"Build" ]];
  self.tabs.selectedSegmentTintColor = [UIColor colorWithRed:.24 green:.22 blue:.35 alpha:1];
  [self.tabs setTitleTextAttributes:@{NSForegroundColorAttributeName : UIColor.secondaryLabelColor}
                           forState:UIControlStateNormal];
  [self.tabs setTitleTextAttributes:@{NSForegroundColorAttributeName : UIColor.whiteColor}
                           forState:UIControlStateSelected];
  [self.tabs addTarget:self action:@selector(switchTab) forControlEvents:UIControlEventValueChanged];
  self.tabs.selectedSegmentIndex = 0;
  self.navigationItem.leftBarButtonItem =
      [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"plus.bubble"]
                                       style:0
                                      target:self
                                      action:@selector(clearChat)];
  self.navigationItem.rightBarButtonItem =
      [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"puzzlepiece.extension"]
                                       style:0
                                      target:self
                                      action:@selector(showSkills)];
  self.chat = [self makeChat];
  UIStackView *stack = [[UIStackView alloc]
      initWithArrangedSubviews:@[ self.tabs, self.chat, bar, self.editor, self.console ]];
  stack.axis = UILayoutConstraintAxisVertical;
  stack.spacing = 8;
  stack.translatesAutoresizingMaskIntoConstraints = NO;
  [self.view addSubview:stack];
  UILayoutGuide *g = self.view.safeAreaLayoutGuide;
  [NSLayoutConstraint activateConstraints:@[
    [stack.leadingAnchor constraintEqualToAnchor:g.leadingAnchor constant:12],
    [stack.trailingAnchor constraintEqualToAnchor:g.trailingAnchor constant:-12],
    [stack.topAnchor constraintEqualToAnchor:g.topAnchor],
    [stack.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor]
  ]];
  bar.hidden = YES;
  self.editor.hidden = YES;
  self.console.hidden = YES;
}
- (void)hideKeys {
  [self.view endEditing:YES];
}
- (BOOL)writeSource {
  NSError *e = nil;
  BOOL ok = [self.editor.text writeToFile:[self path:@"main.m"]
                               atomically:YES
                                 encoding:NSUTF8StringEncoding
                                    error:&e];
  if (!ok || self.tabs.selectedSegmentIndex == 1)
    self.console.text = ok ? @"Đã lưu main.m" : e.localizedDescription;
  return ok;
}
- (void)saveCode {
  if (self.buildButton.enabled && [self writeSource])
    [self notice:@"Đã lưu main.m"];
}
- (void)buildIPA {
  if (!self.buildButton.enabled)
    return;
  self.tabs.selectedSegmentIndex = 2;
  [self switchTab];
  if (![self writeSource])
    return;
  self.editor.editable = NO;
  self.buildButton.enabled = NO;
  self.shareButton.enabled = NO;
  self.console.text = @"Đang biên dịch và liên kết…";
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
    NSString *log = [self path:@"build.log"];
    posix_spawn_file_actions_t a;
    int err = posix_spawn_file_actions_init(&a);
    BOOL initialized = err == 0;
    if (!err)
      err = posix_spawn_file_actions_addopen(&a, 1, log.fileSystemRepresentation,
                                             O_WRONLY | O_CREAT | O_TRUNC, 0600);
    if (!err)
      err = posix_spawn_file_actions_adddup2(&a, 1, 2);
    pid_t pid = 0;
    int status = 0;
    char *argv[] = {(char *)StudioPython.fileSystemRepresentation,
                    "-I",
                    "-c",
                    (char *)StudioBuilder.UTF8String,
                    (char *)self.work.fileSystemRepresentation,
                    (char *)StudioSDK.fileSystemRepresentation,
                    NULL};
    char *env[] = {"PATH=/usr/bin:/bin", NULL};
    if (!err)
      err = posix_spawn(&pid, argv[0], &a, NULL, argv, env);
    if (initialized)
      posix_spawn_file_actions_destroy(&a);
    if (!err)
      while (waitpid(pid, &status, 0) < 0) {
        if (errno != EINTR) {
          err = errno;
          break;
        }
      }
    NSString *message =
        err ? [NSString stringWithFormat:@"Không chạy được Python (%d): %s", err, strerror(err)]
            : [NSString stringWithContentsOfFile:log encoding:NSUTF8StringEncoding error:nil];
    BOOL ok = !err && WIFEXITED(status) && WEXITSTATUS(status) == 0 &&
              [[NSFileManager defaultManager] fileExistsAtPath:[self path:@"PocketDemo.ipa"]];
    dispatch_async(dispatch_get_main_queue(), ^{
      self.editor.editable = YES;
      self.buildButton.enabled = YES;
      self.shareButton.enabled = ok;
      self.console.text = message.length ? message : @"Không có log. Kiểm tra quyền chạy Python.";
    });
  });
}
- (void)exportCode {
  if (!self.buildButton.enabled || ![self writeSource])
    return;
  UIActivityViewController *sheet = [[UIActivityViewController alloc]
      initWithActivityItems:@[ [NSURL fileURLWithPath:[self path:@"main.m"]] ]
      applicationActivities:nil];
  sheet.popoverPresentationController.sourceView = self.editor;
  [self presentViewController:sheet animated:YES completion:nil];
}
- (void)shareIPA {
  UIActivityViewController *sheet = [[UIActivityViewController alloc]
      initWithActivityItems:@[ [NSURL fileURLWithPath:[self path:@"PocketDemo.ipa"]] ]
      applicationActivities:nil];
  sheet.popoverPresentationController.sourceView = self.shareButton;
  [self presentViewController:sheet animated:YES completion:nil];
}
- (void)textViewDidChange:(UITextView *)v {
  if (v == self.prompt) {
    [self resizeDraft];
    return;
  }
  self.shareButton.enabled = NO;
}
- (void)resizeDraft {
  self.hint.hidden = self.prompt.text.length > 0;
  CGFloat width = self.prompt.bounds.size.width;
  CGFloat h = width > 0 ? [self.prompt sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height : 38;
  self.promptHeight.constant = MIN(104, MAX(38, h));
}
- (void)switchTab {
  [self hideKeys];
  NSInteger i = self.tabs.selectedSegmentIndex;
  [UIView transitionWithView:self.view
                    duration:.18
                     options:UIViewAnimationOptionTransitionCrossDissolve
                  animations:^{
                    self.tools.hidden = i == 0;
                    self.chat.hidden = i != 0;
                    self.editor.hidden = i != 1;
                    self.console.hidden = i != 2;
                    self.navigationItem.rightBarButtonItem.image =
                        [UIImage systemImageNamed:i == 2 ? @"cloud" : @"puzzlepiece.extension"];
                    self.navigationItem.rightBarButtonItem.action =
                        i == 2 ? @selector(actions) : @selector(showSkills);
                  }
                  completion:nil];
}
- (void)notice:(NSString *)msg {
  UIAlertController *a = [UIAlertController alertControllerWithTitle:@"Horizon Studio"
                                                             message:msg
                                                      preferredStyle:1];
  [a addAction:[UIAlertAction actionWithTitle:@"OK" style:0 handler:nil]];
  [self presentViewController:a animated:YES completion:nil];
}
- (UIView *)makeChat {
  self.skills = [NSMutableDictionary
      dictionaryWithDictionary:[NSUserDefaults.standardUserDefaults dictionaryForKey:@"skills"] ?: @{}];
  self.history = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
  self.history.dataSource = self;
  self.history.separatorStyle = UITableViewCellSeparatorStyleNone;
  self.history.rowHeight = UITableViewAutomaticDimension;
  self.history.estimatedRowHeight = 84;
  self.history.allowsSelection = NO;
  self.history.backgroundView = [self welcome];
  self.history.backgroundColor = UIColor.clearColor;
  self.history.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
  self.prompt = [UITextView new];
  self.prompt.backgroundColor = UIColor.clearColor;
  self.prompt.font = [UIFont systemFontOfSize:16];
  self.prompt.accessibilityLabel = @"Nhắn Horizon";
  NSLayoutConstraint *height = [self.prompt.heightAnchor constraintEqualToConstant:38];
  self.promptHeight = height;
  self.prompt.delegate = self;
  self.hint = [UILabel new];
  self.hint.text = @"Nhắn Horizon…";
  self.hint.font = self.prompt.font;
  self.hint.textColor = UIColor.secondaryLabelColor;
  self.hint.frame = CGRectMake(5, 8, 190, 20);
  [self.prompt addSubview:self.hint];
  height.priority = 999;
  height.active = YES;
  self.prompt.smartQuotesType = UITextSmartQuotesTypeNo;
  self.prompt.smartDashesType = UITextSmartDashesTypeNo;
  self.model = [self button:@"Local ▾" action:@selector(configure)];
  self.send = [self button:@"↑" action:@selector(submit)];
  self.send.titleLabel.font = [UIFont boldSystemFontOfSize:22];
  self.send.backgroundColor = self.view.tintColor;
  self.send.tintColor = UIColor.blackColor;
  self.send.layer.cornerRadius = 17;
  UIStackView *row = [[UIStackView alloc] initWithArrangedSubviews:@[
    [self button:@"＋ Skills" action:@selector(showSkills)], self.model, [UIView new],
    [self button:@"⌄" action:@selector(hideKeys)], self.send
  ]];
  row.spacing = 14;
  UIStackView *box = [[UIStackView alloc] initWithArrangedSubviews:@[ self.prompt, row ]];
  box.axis = UILayoutConstraintAxisVertical;
  box.spacing = 6;
  box.layer.borderWidth = 1;
  box.layer.borderColor = [UIColor colorWithWhite:1 alpha:.12].CGColor;
  box.backgroundColor = [UIColor colorWithWhite:1 alpha:.085];
  box.layer.cornerRadius = 22;
  box.layoutMarginsRelativeArrangement = YES;
  box.layoutMargins = UIEdgeInsetsMake(7, 12, 10, 10);
  [self.send.widthAnchor constraintEqualToConstant:36].active = YES;
  UIStackView *page = [[UIStackView alloc] initWithArrangedSubviews:@[ self.history, box ]];
  page.axis = UILayoutConstraintAxisVertical;
  page.spacing = 8;
  [self clearChat];
  return page;
}
- (void)clearChat {
  if (self.busy)
    return;
  self.messages = [NSMutableArray new];
  self.prompt.text = @"";
  [self resizeDraft];
  self.lines = [NSMutableArray new];
  self.history.backgroundView.hidden = NO;
  [self.history reloadData];
  if (self.tabs.selectedSegmentIndex != 0) {
    self.tabs.selectedSegmentIndex = 0;
    [self switchTab];
  }
}
- (UIView *)welcome {
  UIView *bg = [UIView new];
  UIImageView *logo = [[UIImageView alloc] initWithImage:[UIImage imageNamed:@"Icon60"]];
  logo.layer.cornerRadius = 15;
  logo.clipsToBounds = YES;
  [logo.widthAnchor constraintEqualToConstant:54].active = YES;
  [logo.heightAnchor constraintEqualToConstant:54].active = YES;
  UILabel *title = [UILabel new];
  title.text = @"Hôm nay mình làm gì?";
  title.font = [UIFont boldSystemFontOfSize:24];
  UIStackView *items = [[UIStackView alloc] initWithArrangedSubviews:@[ logo, title ]];
  items.axis = UILayoutConstraintAxisVertical;
  items.alignment = UIStackViewAlignmentCenter;
  items.spacing = 15;
  for (NSString *name in @[ @"Mở trình soạn thảo", @"Khám phá Skills", @"Kết nối AI" ]) {
    UIButton *button = [self button:name action:@selector(shortcut:)];
    button.tag = items.arrangedSubviews.count;
    UIButtonConfiguration *config = [UIButtonConfiguration tintedButtonConfiguration];
    config.title = name;
    config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    config.image =
        [UIImage systemImageNamed:@[ @"chevron.left.forwardslash.chevron.right", @"sparkles",
                                     @"bolt" ][button.tag - 2]];
    config.imagePadding = 9;
    button.configuration = config;
    [items addArrangedSubview:button];
  }
  [bg addSubview:items];
  items.translatesAutoresizingMaskIntoConstraints = NO;
  [NSLayoutConstraint activateConstraints:@[
    [items.centerXAnchor constraintEqualToAnchor:bg.centerXAnchor],
    [items.centerYAnchor constraintEqualToAnchor:bg.centerYAnchor]
  ]];
  return bg;
}
- (void)shortcut:(UIButton *)button {
  if (button.tag == 2) {
    self.tabs.selectedSegmentIndex = 1;
    [self switchTab];
  } else if (button.tag == 3)
    [self showSkills];
  else
    [self configure];
}
- (NSInteger)tableView:(UITableView *)table numberOfRowsInSection:(NSInteger)section {
  return self.lines.count;
}
- (UITableViewCell *)tableView:(UITableView *)table cellForRowAtIndexPath:(NSIndexPath *)index {
  NSArray *entry = self.lines[index.row];
  BOOL user = [entry[1] boolValue];
  NSString *key = user ? @"mine" : @"reply";
  UITableViewCell *cell = [table dequeueReusableCellWithIdentifier:key];
  if (!cell) {
    cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:key];
    cell.backgroundColor = UIColor.clearColor;
    UITextView *body = [UITextView new];
    body.tag = 101;
    body.editable = NO;
    body.scrollEnabled = NO;
    body.backgroundColor =
        user ? [UIColor colorWithRed:.22 green:.2 blue:.33 alpha:1] : UIColor.clearColor;
    body.layer.cornerRadius = 18;
    body.textContainerInset = user ? UIEdgeInsetsMake(10, 10, 10, 10) : UIEdgeInsetsMake(3, 0, 3, 0);
    body.translatesAutoresizingMaskIntoConstraints = NO;
    UIView *v = cell.contentView;
    [v addSubview:body];
    [NSLayoutConstraint activateConstraints:@[
      [body.topAnchor constraintEqualToAnchor:v.topAnchor constant:9],
      [body.bottomAnchor constraintEqualToAnchor:v.bottomAnchor constant:-9],
      [body.trailingAnchor constraintEqualToAnchor:v.trailingAnchor constant:-3]
    ]];
    if (user) {
      [body.widthAnchor constraintLessThanOrEqualToAnchor:v.widthAnchor multiplier:.86].active = YES;
    } else
      [body.leadingAnchor constraintEqualToAnchor:v.leadingAnchor constant:2].active = YES;
  }
  UITextView *body = (UITextView *)[cell.contentView viewWithTag:101];
  NSMutableAttributedString *msg = [NSMutableAttributedString new];
  if (!user)
    [msg appendAttributedString:[[NSAttributedString alloc]
                                    initWithString:@"✦  Horizon\n"
                                        attributes:@{
                                          NSFontAttributeName : [UIFont boldSystemFontOfSize:14],
                                          NSForegroundColorAttributeName : self.view.tintColor
                                        }]];
  NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
  style.lineSpacing = 4;
  style.paragraphSpacingBefore = 5;
  [msg appendAttributedString:[[NSAttributedString alloc]
                                  initWithString:entry[0]
                                      attributes:@{
                                        NSParagraphStyleAttributeName : style,
                                        NSForegroundColorAttributeName : UIColor.labelColor,
                                        NSFontAttributeName : [UIFont systemFontOfSize:16]
                                      }]];
  body.attributedText = msg;
  return cell;
}
- (void)line:(NSString *)text user:(BOOL)user {
  self.history.backgroundView.hidden = YES;
  [self.lines addObject:@[ text, @(user) ]];
  NSIndexPath *path = [NSIndexPath indexPathForRow:self.lines.count - 1 inSection:0];
  [self.history insertRowsAtIndexPaths:@[ path ] withRowAnimation:UITableViewRowAnimationFade];
  [self.history scrollToRowAtIndexPath:path
                      atScrollPosition:UITableViewScrollPositionBottom
                              animated:YES];
}
- (void)configure {
  if (self.busy)
    return;
  UIAlertController *a =
      [UIAlertController alertControllerWithTitle:@"AI · Chat Completions"
                                          message:@"Tin nhắn gửi tới API đã chọn, có thể tính phí. Khóa "
                                                  @"chỉ giữ trong RAM. Chat sẽ được đặt lại."
                                   preferredStyle:1];
  for (NSString *v in @[ @"https://api.openai.com/v1/chat/completions", @"Model ID", @"API key" ])
    [a addTextFieldWithConfigurationHandler:^(UITextField *f) {
      f.placeholder = v;
      f.autocapitalizationType = 0;
      f.autocorrectionType = UITextAutocorrectionTypeNo;
      f.secureTextEntry = [v isEqual:@"API key"];
      if ([v hasPrefix:@"https"])
        f.text = self.endpoint ?: v;
    }];
  [a addAction:[UIAlertAction actionWithTitle:@"Local"
                                        style:0
                                      handler:^(UIAlertAction *x) {
                                        self.engine = nil;
                                        self.key = nil;
                                        [self.model setTitle:@"Local ▾" forState:0];
                                        [self clearChat];
                                      }]];
  [a addAction:[UIAlertAction
                   actionWithTitle:@"Kết nối"
                             style:0
                           handler:^(UIAlertAction *x) {
                             NSURL *u = [NSURL URLWithString:a.textFields[0].text];
                             if (![u.scheme.lowercaseString isEqual:@"https"] || !u.host.length ||
                                 u.user || u.password || u.query || !a.textFields[1].text.length ||
                                 !a.textFields[2].text.length) {
                               [self notice:@"Cần URL HTTPS đầy đủ, model và API key."];
                               return;
                             }
                             self.endpoint = u.absoluteString;
                             self.engine = a.textFields[1].text;
                             self.key = a.textFields[2].text;
                             [self.model setTitle:@"AI ▾" forState:0];
                             [self clearChat];
                             [self line:[NSString stringWithFormat:@"%@ · %@", u.host, self.engine]
                                   user:NO];
                           }]];
  [self display:a];
}
- (void)display:(UIAlertController *)a {
  [a addAction:[UIAlertAction actionWithTitle:@"Hủy" style:UIAlertActionStyleCancel handler:nil]];
  a.popoverPresentationController.sourceView = self.view;
  [self presentViewController:a animated:YES completion:nil];
}

- (void)submit {
  NSString *s =
      [self.prompt.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
  if (!s.length || self.busy)
    return;
  self.prompt.text = @"";
  [self resizeDraft];
  [self line:s user:YES];
  if (self.engine) {
    [self ask:s];
    return;
  }
  NSString *q = s.lowercaseString;
  if ([@[ @"hi", @"hello", @"chào", @"xin chào" ] containsObject:q]) {
    [self line:@"Chào mày! Đang ở chế độ Local. Gõ “thống kê” để xem main.m hoặc chọn Local ▾ để kết "
               @"nối AI."
          user:NO];
    return;
  }
  if ([q isEqual:@"build"] || [q isEqual:@"build ipa"]) {
    [self buildIPA];
    return;
  }
  if ([q isEqual:@"actions"]) {
    [self actions];
    return;
  }
  if ([q isEqual:@"lưu"]) {
    [self saveCode];
    return;
  }
  if ([q isEqual:@"thống kê"]) {
    [self line:[NSString
                   stringWithFormat:@"main.m · %lu dòng · %lu byte",
                                    (unsigned long)[self.editor.text componentsSeparatedByString:@"\n"]
                                        .count,
                                    (unsigned long)[self.editor.text
                                        lengthOfBytesUsingEncoding:NSUTF8StringEncoding]]
          user:NO];
    return;
  }
  [self line:@"Local chỉ nhận: lưu, build, actions, thống kê. Chọn AI để chat tự do." user:NO];
}
// Never forward bearer credentials through redirects.
- (void)URLSession:(NSURLSession *)session
                          task:(NSURLSessionTask *)task
    willPerformHTTPRedirection:(NSHTTPURLResponse *)response
                    newRequest:(NSURLRequest *)request
             completionHandler:(void (^)(NSURLRequest *))completionHandler {
  completionHandler(nil);
}
- (void)post:(NSString *)url
       token:(NSString *)token
        body:(NSDictionary *)body
        done:(void (^)(NSInteger, NSData *, NSString *))done {
  NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:url]];
  r.HTTPMethod = @"POST";
  r.timeoutInterval = 90;
  [r setValue:[@"Bearer " stringByAppendingString:token] forHTTPHeaderField:@"Authorization"];
  [r setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
  r.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
  NSURLSession *session =
      [NSURLSession sessionWithConfiguration:NSURLSessionConfiguration.ephemeralSessionConfiguration
                                    delegate:self
                               delegateQueue:NSOperationQueue.mainQueue];
  [[session dataTaskWithRequest:r
              completionHandler:^(NSData *d, NSURLResponse *response, NSError *e) {
                done([(NSHTTPURLResponse *)response statusCode], d, e.localizedDescription);
              }] resume];
  [session finishTasksAndInvalidate];
}
- (void)ask:(NSString *)s {
  self.busy = YES;
  self.send.enabled = NO;
  [self.send setTitle:@"…" forState:0];
  NSDictionary *msg = @{@"role" : @"user", @"content" : s};
  [self post:self.endpoint
       token:self.key
        body:@{@"model" : self.engine, @"messages" : [self.messages arrayByAddingObject:msg]}
        done:^(NSInteger status, NSData *d, NSString *error) {
          self.busy = NO;
          self.send.enabled = YES;
          [self.send setTitle:@"↑" forState:0];
          id json = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil] : nil;
          id choices = [json isKindOfClass:NSDictionary.class] ? json[@"choices"] : nil;
          id first = [choices isKindOfClass:NSArray.class] ? [choices firstObject] : nil;
          id message = [first isKindOfClass:NSDictionary.class] ? first[@"message"] : nil;
          id result = [message isKindOfClass:NSDictionary.class] ? message[@"content"] : nil;
          if (status != 200 || ![result isKindOfClass:NSString.class] || ![result length]) {
            [self line:error
                           ?: [NSString stringWithFormat:
                                            @"HTTP %ld · kiểm tra endpoint, model, quyền và hạn mức.",
                                            (long)status]
                  user:NO];
            return;
          }
          [self.messages addObjectsFromArray:@[ msg, @{@"role" : @"assistant", @"content" : result} ]];
          if (self.messages.count > 12)
            [self.messages removeObjectsInRange:NSMakeRange(0, 2)];
          [self line:result user:NO];
        }];
}
- (void)showSkills {
  UIAlertController *a =
      [UIAlertController alertControllerWithTitle:@"Skills & Plugins"
                                          message:@"Gói JSON chỉ thêm prompt, không chạy script."
                                   preferredStyle:0];
  NSDictionary *base = @{
    @"Review" : @"Review code Objective-C dưới đây, chỉ ra lỗi và cách sửa.",
    @"Debug" : @"Phân tích log build iOS sau và đề xuất bản sửa."
  };
  NSMutableDictionary *all = [self.skills mutableCopy];
  [all addEntriesFromDictionary:base];
  for (NSString *name in [all.allKeys sortedArrayUsingSelector:@selector(compare:)])
    [a addAction:[UIAlertAction actionWithTitle:name
                                          style:0
                                        handler:^(UIAlertAction *x) {
                                          self.tabs.selectedSegmentIndex = 0;
                                          [self switchTab];
                                          self.prompt.text = all[name];
                                          [self resizeDraft];
                                          [self.prompt becomeFirstResponder];
                                        }]];
  for (NSString *item in @[ @"main.m", @"Log" ])
    [a addAction:
            [UIAlertAction
                actionWithTitle:[@"Đính kèm " stringByAppendingString:item]
                          style:0
                        handler:^(UIAlertAction *x) {
                          if (!self.engine) {
                            [self notice:@"Chọn AI trước khi đính kèm."];
                            return;
                          }
                          NSString *text = [item isEqual:@"Log"] ? self.console.text : self.editor.text;
                          UIAlertController *b = [UIAlertController
                              alertControllerWithTitle:@"Thêm vào bản nháp?"
                                               message:[NSString
                                                           stringWithFormat:
                                                               @"Khi bấm ↑, %@ sẽ nhận nội dung này và "
                                                               @"có thể nhận lại trong lịch sử chat. "
                                                               @"Kiểm tra bí mật trước khi gửi.",
                                                               [NSURL URLWithString:self.endpoint].host]
                                        preferredStyle:1];
                          [b addAction:[UIAlertAction actionWithTitle:@"Thêm"
                                                                style:0
                                                              handler:^(UIAlertAction *y) {
                                                                self.tabs.selectedSegmentIndex = 0;
                                                                [self switchTab];
                                                                self.prompt.text = [NSString
                                                                    stringWithFormat:@"%@\n%@:\n%@",
                                                                                     self.prompt.text,
                                                                                     item, text];
                                                                [self resizeDraft];
                                                              }]];
                          [self display:b];
                        }]];
  [a addAction:[UIAlertAction actionWithTitle:@"Cài JSON từ clipboard"
                                        style:0
                                      handler:^(UIAlertAction *x) {
                                        [self install];
                                      }]];
  if (self.skills.count)
    [a addAction:[UIAlertAction actionWithTitle:@"Gỡ toàn bộ gói đã cài"
                                          style:UIAlertActionStyleDestructive
                                        handler:^(UIAlertAction *x) {
                                          [self.skills removeAllObjects];
                                          [NSUserDefaults.standardUserDefaults
                                              removeObjectForKey:@"skills"];
                                        }]];
  [self display:a];
}
- (void)install {
  NSData *d = [UIPasteboard.generalPasteboard.string dataUsingEncoding:NSUTF8StringEncoding];
  id pack = d.length && d.length < 32768 ? [NSJSONSerialization JSONObjectWithData:d options:0 error:nil]
                                         : nil;
  if (![pack isKindOfClass:NSDictionary.class] || ![pack count]) {
    [self notice:@"Cần JSON: {\"Tên skill\":\"Prompt\"} dưới 32 KB"];
    return;
  }
  NSMutableDictionary *next = [self.skills mutableCopy];
  for (NSString *k in pack) {
    if (!k.length || k.length > 32 || [@[ @"Review", @"Debug" ] containsObject:k] ||
        ![pack[k] isKindOfClass:NSString.class] || ![pack[k] length] || [pack[k] length] > 2000) {
      [self notice:@"Tên hoặc prompt không hợp lệ."];
      return;
    }
    next[k] = pack[k];
  }
  if (next.count > 20) {
    [self notice:@"Tối đa 20 skill."];
    return;
  }
  self.skills = next;
  [NSUserDefaults.standardUserDefaults setObject:next forKey:@"skills"];
  [self notice:@"Đã cài vào + Skills."];
}
- (void)actions {
  UIAlertController *a = [UIAlertController
      alertControllerWithTitle:@"GitHub Actions"
                       message:@"Chạy workflow_dispatch trên code đã push. Không gửi main.m. Có thể tốn "
                               @"phút CI. Token Actions: write chỉ dùng một lần."
                preferredStyle:1];
  for (NSString *v in @[ @"owner/repo", @"build.yml", @"branch hoặc tag", @"GitHub token" ])
    [a addTextFieldWithConfigurationHandler:^(UITextField *f) {
      f.placeholder = v;
      f.secureTextEntry = [v hasSuffix:@"token"];
      f.autocapitalizationType = 0;
      f.autocorrectionType = UITextAutocorrectionTypeNo;
    }];
  [a addAction:
          [UIAlertAction
              actionWithTitle:@"Xem trước"
                        style:0
                      handler:^(UIAlertAction *x) {
                        NSString *repo = a.textFields[0].text, *file = a.textFields[1].text,
                                 *ref = a.textFields[2].text, *token = a.textFields[3].text;
                        if (![[NSPredicate
                                predicateWithFormat:@"SELF MATCHES %@",
                                                    @"[A-Za-z0-9_-]+/[A-Za-z0-9_-][A-Za-z0-9_.-]*"]
                                evaluateWithObject:repo] ||
                            ![[NSPredicate
                                predicateWithFormat:@"SELF MATCHES %@", @"[A-Za-z0-9_.-]+[.]ya?ml"]
                                evaluateWithObject:file] ||
                            !ref.length || !token.length) {
                          [self notice:@"Thiếu repo, workflow YAML, ref hoặc token."];
                          return;
                        }
                        NSString *path =
                            [NSString stringWithFormat:@"%@/actions/workflows/%@", repo, file];
                        UIAlertController *b = [UIAlertController
                            alertControllerWithTitle:@"Chạy trên GitHub?"
                                             message:[NSString
                                                         stringWithFormat:
                                                             @"%@\nRef: %@ · inputs mặc định", path, ref]
                                      preferredStyle:1];
                        [b addAction:
                                [UIAlertAction
                                    actionWithTitle:@"Chạy"
                                              style:0
                                            handler:^(UIAlertAction *y) {
                                              [self
                                                   post:[NSString
                                                            stringWithFormat:@"https://api.github.com/"
                                                                             @"repos/%@/dispatches",
                                                                             path]
                                                  token:token
                                                   body:@{@"ref" : ref}
                                                   done:^(NSInteger status, NSData *d, NSString *e) {
                                                     if (status < 200 || status >= 300) {
                                                       [self
                                                           notice:e
                                                                      ?: [NSString
                                                                             stringWithFormat:
                                                                                 @"GitHub HTTP %ld · "
                                                                                 @"kiểm tra quyền, ref "
                                                                                 @"và inputs bắt buộc.",
                                                                                 (long)status]];
                                                       return;
                                                     }
                                                     [self notice:@"Đã gửi yêu cầu. Xem kết quả trong "
                                                                  @"GitHub Actions."];
                                                     [UIApplication.sharedApplication
                                                                   openURL:
                                                                       [NSURL
                                                                           URLWithString:
                                                                               [@"https://github.com/"
                                                                                   stringByAppendingString:
                                                                                       path]]
                                                                   options:@{}
                                                         completionHandler:nil];
                                                   }];
                                            }]];
                        [self display:b];
                      }]];
  [self display:a];
}
@end
