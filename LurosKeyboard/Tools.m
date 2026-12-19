#import <UIKit/UIKit.h>
#import <objc/runtime.h>

// Resolve only the active responder, without swizzling keyboard or text events.
static __weak UIResponder *current;
@implementation UIResponder (LVCActiveInput)
- (void)lvc38_currentInput:(id)sender {current=self;}
@end
static BOOL eligible(id f){
    if(![f conformsToProtocol:@protocol(UIKeyInput)] || ![f respondsToSelector:@selector(isSecureTextEntry)] || [f isSecureTextEntry])return NO;
    if([f respondsToSelector:@selector(textContentType)]){
        NSString *type=[f textContentType];
        if(type && [@[UITextContentTypePassword,UITextContentTypeNewPassword,UITextContentTypeOneTimeCode,UITextContentTypeCreditCardNumber] containsObject:type])return NO;
    }
    if([f respondsToSelector:@selector(keyboardType)]){
        UIKeyboardType k=[f keyboardType];if(k==UIKeyboardTypeNumberPad||k==UIKeyboardTypePhonePad||k==UIKeyboardTypeASCIICapableNumberPad)return NO;
    }
    return YES;
}
static NSURL *store(void){
    NSURL *dir=[NSFileManager.defaultManager URLsForDirectory:NSLibraryDirectory inDomains:NSUserDomainMask].firstObject;
    return [dir URLByAppendingPathComponent:@"vn.lvc38.clips.json"];
}
#import <sqlite3.h>
#import "Languages.h"
@interface LVCToolsSheet:UIViewController<UITableViewDataSource,UITableViewDelegate,UITextViewDelegate>
@property(nonatomic,weak) UIView<UIKeyInput> *target;
@property(nonatomic) BOOL clips;
@end
static __weak LVCToolsSheet *active;
static void refresh(void);
@implementation LVCToolsSheet {
    UIStackView *stack;
    UITextView *source,*output;
    UITextField *search;
    UILabel *status;
    UITableView *table;
    sqlite3 *db;
    NSInteger page,ttl;
    NSTimer *timer;
    UIButton *expiry,*prev,*next;
    NSURLSession *session;
    NSCache *cache;
    NSArray *filtered;
    UIButton *from,*to,*insert,*copyButton;
    NSInteger src,dst;
    NSURLSessionDataTask *task;
    NSUInteger generation;
    NSString *selected;
    NSInteger startOffset,endOffset;
}
-(UIButton*)button:(NSString*)label icon:(NSString*)icon action:(SEL)action {
    UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];UIButtonConfiguration *cfg=UIButtonConfiguration.tintedButtonConfiguration;
    cfg.title=label;cfg.image=[UIImage systemImageNamed:icon];cfg.imagePadding=5;cfg.cornerStyle=UIButtonConfigurationCornerStyleMedium;b.configuration=cfg;
    b.titleLabel.adjustsFontSizeToFitWidth=YES;if(action)[b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];return b;
}
-(void)row:(NSArray*)buttons {
    UIStackView *r=[[UIStackView alloc]initWithArrangedSubviews:buttons];r.spacing=8;r.distribution=UIStackViewDistributionFillEqually;[stack addArrangedSubview:r];[r.heightAnchor constraintEqualToConstant:44].active=YES;
}
-(void)viewDidLoad {
    [super viewDidLoad];self.view.backgroundColor=UIColor.systemGroupedBackgroundColor;
    stack=[UIStackView new];stack.axis=UILayoutConstraintAxisVertical;stack.spacing=10;stack.translatesAutoresizingMaskIntoConstraints=NO;[self.view addSubview:stack];
    UILayoutGuide *safe=self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[[stack.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],[stack.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],[stack.topAnchor constraintEqualToAnchor:safe.topAnchor constant:16],[stack.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor constant:-8]]];
    UILabel *title=[UILabel new];title.font=[UIFont boldSystemFontOfSize:24];title.text=_clips?@"Bộ nhớ tạm":@"Dịch văn bản";
    UIStackView *header=[[UIStackView alloc]initWithArrangedSubviews:@[title,[self button:@"" icon:@"xmark" action:@selector(close)]]];[stack addArrangedSubview:header];
    status=[UILabel new];status.font=[UIFont systemFontOfSize:13];status.numberOfLines=2;status.textColor=UIColor.secondaryLabelColor;
    if(_clips)[self buildClips];else [self buildTranslation];
    [stack addArrangedSubview:status];
}
-(void)close{[self dismissViewControllerAnimated:YES completion:nil];}
-(void)viewDidDisappear:(BOOL)animated{[super viewDidDisappear:animated];[task cancel];generation++;if(active==self){active=nil;dispatch_async(dispatch_get_main_queue(),^{if(self.target.isFirstResponder)refresh();});}}
-(void)paste:(NSString*)value {
    UIView<UIKeyInput> *field=_target;
    if(!value.length||!field.window||!eligible(field)){status.text=@"Ô nhập không còn khả dụng. Hãy sao chép thay thế.";return;}
    BOOL restoreSelection=selected.length>0;
    [self dismissViewControllerAnimated:YES completion:^{
        if(!field.window||!eligible(field)||![field becomeFirstResponder])return;
        if(restoreSelection && [field conformsToProtocol:@protocol(UITextInput)]){
            id<UITextInput> f=(id)field;UITextPosition *a=[f positionFromPosition:f.beginningOfDocument offset:self->startOffset],*b=[f positionFromPosition:f.beginningOfDocument offset:self->endOffset];
            UITextRange *range=a&&b?[f textRangeFromPosition:a toPosition:b]:nil;
            if(!range||![[f textInRange:range] isEqual:self->selected])return;f.selectedTextRange=range;
        }
        [field insertText:value];
    }];
}
-(void)buildClips {
    if(![self openClips]){status.text=@"Không mở được bộ nhớ tạm.";return;}
    ttl=[[NSUserDefaults.standardUserDefaults objectForKey:@"vn.lvc38.ttl"]?:@86400 integerValue];
    expiry=[self button:@"" icon:@"timer" action:nil];[self expiryMenu];
    prev=[self button:@"" icon:@"chevron.left" action:@selector(prevPage)];next=[self button:@"" icon:@"chevron.right" action:@selector(nextPage)];
    UIStackView *controls=[[UIStackView alloc]initWithArrangedSubviews:@[prev,expiry,next]];controls.spacing=6;[stack addArrangedSubview:controls];
    for(UIButton *b in @[prev,next])[b.widthAnchor constraintEqualToConstant:46].active=YES;
    __weak typeof(self) weak=self;timer=[NSTimer scheduledTimerWithTimeInterval:60 repeats:YES block:^(NSTimer *t){[weak refresh];}];
    [self row:@[[self button:@"Lưu từ iOS" icon:@"plus" action:@selector(saveClip)],[self button:@"Xoá" icon:@"trash" action:@selector(clearClips)]]];
    search=[UITextField new];search.placeholder=@"Tìm trong các đoạn đã lưu";search.borderStyle=UITextBorderStyleRoundedRect;search.clearButtonMode=UITextFieldViewModeAlways;[search addTarget:self action:@selector(filter) forControlEvents:UIControlEventEditingChanged];[stack addArrangedSubview:search];
    table=[[UITableView alloc]initWithFrame:CGRectZero style:UITableViewStylePlain];table.layer.cornerRadius=14;table.dataSource=self;table.delegate=self;table.keyboardDismissMode=UIScrollViewKeyboardDismissModeOnDrag;[stack addArrangedSubview:table];[self refresh];
}
-(void)dealloc { [timer invalidate];if(db)sqlite3_close(db);[session invalidateAndCancel]; }
-(BOOL)write:(const char*)sql item:(NSDictionary*)item {
    sqlite3_stmt *q=NULL;
    if(!db||sqlite3_prepare_v2(db,sql,-1,&q,NULL)!=SQLITE_OK)return NO;
    if(item){sqlite3_bind_text(q,1,[item[@"text"] UTF8String],-1,SQLITE_TRANSIENT);sqlite3_bind_double(q,2,[item[@"time"] doubleValue]);sqlite3_bind_int(q,3,[item[@"pin"]boolValue]);}
    BOOL ok=sqlite3_step(q)==SQLITE_DONE;sqlite3_finalize(q);return ok;
}
-(BOOL)saveItem:(NSDictionary*)item {
    return [self write:"INSERT OR REPLACE INTO clips(text,time,pin) VALUES(?1,?2,?3)" item:item];
}
-(BOOL)openClips {
    NSURL *url=[store().URLByDeletingLastPathComponent URLByAppendingPathComponent:@"vn.lvc38.clips.sqlite"];
    if(sqlite3_open_v2(url.fileSystemRepresentation,&db,SQLITE_OPEN_READWRITE|SQLITE_OPEN_CREATE|SQLITE_OPEN_FILEPROTECTION_COMPLETE,NULL)!=SQLITE_OK)return NO;
    [url setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];
    if(sqlite3_exec(db,"PRAGMA secure_delete=ON; CREATE TABLE IF NOT EXISTS clips(text TEXT PRIMARY KEY,time REAL NOT NULL,pin INTEGER NOT NULL);CREATE INDEX IF NOT EXISTS byDate ON clips(pin DESC,time DESC);",NULL,NULL,NULL)!=SQLITE_OK)return NO;
    NSData *d=[NSData dataWithContentsOfURL:store()];if(!d)return YES;
    id list=[NSJSONSerialization JSONObjectWithData:d options:0 error:nil];if(![list isKindOfClass:NSArray.class])return NO;
    if(![self write:"BEGIN" item:nil])return NO;
    for(id i in list)if(![i isKindOfClass:NSDictionary.class]||![i[@"text"]isKindOfClass:NSString.class]||![i[@"time"]isKindOfClass:NSNumber.class]||![i[@"pin"]isKindOfClass:NSNumber.class]||![self saveItem:i]){[self write:"ROLLBACK" item:nil];return NO;}
    return [self write:"COMMIT" item:nil]&&[NSFileManager.defaultManager removeItemAtURL:store() error:nil];
}
-(void)expiryMenu {
    NSArray *labels=@[@"Không tự xoá",@"1 giờ",@"1 ngày",@"3 ngày",@"1 tuần"];
    NSArray *values=@[@0,@3600,@86400,@259200,@604800];
    NSMutableArray *actions=[NSMutableArray array];__weak typeof(self) weak=self;
    for(int i=0;i<values.count;i++){
        NSInteger seconds=[values[i] integerValue];
        UIAction *a=[UIAction actionWithTitle:labels[i] image:nil identifier:nil handler:^(UIAction *x){
            LVCToolsSheet *k=weak;if(!k)return;
            void (^apply)(void)=^{k->ttl=seconds;[NSUserDefaults.standardUserDefaults setInteger:seconds forKey:@"vn.lvc38.ttl"];[k expiryMenu];[k refresh];};
            if(!seconds||(k->ttl&&seconds>=k->ttl)){apply();return;}
            UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"Đổi thời hạn?" message:@"Các mục chưa ghim quá hạn sẽ bị xoá ngay." preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:@"Huỷ" style:UIAlertActionStyleCancel handler:nil]];
            [alert addAction:[UIAlertAction actionWithTitle:@"Áp dụng" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a){apply();}]];[k presentViewController:alert animated:YES completion:nil];
        }];
        if(ttl==seconds){a.state=UIMenuElementStateOn;UIButtonConfiguration *cfg=expiry.configuration;cfg.title=seconds?[@"Tự xoá sau " stringByAppendingString:labels[i]]:labels[i];expiry.configuration=cfg;}
        [actions addObject:a];
    }expiry.menu=[UIMenu menuWithChildren:actions];expiry.showsMenuAsPrimaryAction=YES;
}
-(void)filter{page=0;[self refresh];}
-(void)prevPage{if(page)page--;[self refresh];}
-(void)nextPage{page++;[self refresh];}
-(void)refresh {
    if(ttl&&![self write:"DELETE FROM clips WHERE pin=0 AND time<=?2" item:@{@"time":@(NSDate.date.timeIntervalSince1970-ttl)}]){status.text=@"Không dọn được dữ liệu.";return;}
    sqlite3_stmt *q=NULL;
    if(sqlite3_prepare_v2(db,"SELECT text,time,pin FROM clips WHERE ?1='' OR instr(lower(text),lower(?1))>0 ORDER BY pin DESC,time DESC LIMIT 51 OFFSET ?2",-1,&q,NULL)!=SQLITE_OK){status.text=@"Không đọc được lịch sử.";return;}
    sqlite3_bind_text(q,1,(search.text?:@"").UTF8String,-1,SQLITE_TRANSIENT);sqlite3_bind_int64(q,2,page*50);
    NSMutableArray *rows=[NSMutableArray array];while(sqlite3_step(q)==SQLITE_ROW)[rows addObject:@{@"text":[NSString stringWithUTF8String:(const char*)sqlite3_column_text(q,0)],@"time":@(sqlite3_column_double(q,1)),@"pin":@(sqlite3_column_int(q,2))}];sqlite3_finalize(q);
    if(!rows.count&&page){page=0;[self refresh];return;}
    next.enabled=rows.count>50;prev.enabled=page>0;if(next.enabled)[rows removeLastObject];filtered=rows;[table reloadData];
    status.text=[NSString stringWithFormat:@"Trang %ld · Riêng app này · Vuốt trái để ghim hoặc xoá. Mục ghim không hết hạn.",(long)page+1];
}
-(void)saveClip {
    NSString *s=UIPasteboard.generalPasteboard.string;if(!s.length||s.length>10000){status.text=@"Cần văn bản 1–10.000 ký tự và quyền dán.";return;}
    if(![self write:"INSERT INTO clips VALUES(?1,?2,?3) ON CONFLICT(text) DO UPDATE SET time=excluded.time" item:@{@"text":s,@"time":@(NSDate.date.timeIntervalSince1970),@"pin":@NO}]){status.text=@"Không lưu được. Kiểm tra dung lượng.";return;}
    search.text=@"";[self filter];
}
-(void)clearClips {
    UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Xoá nội dung đã lưu?" message:nil preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"Giữ mục ghim" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){[self write:"DELETE FROM clips WHERE pin=0" item:nil];[self refresh];}]];
    [a addAction:[UIAlertAction actionWithTitle:@"Xoá tất cả" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *x){[self write:"DELETE FROM clips" item:nil];[self refresh];}]];
    [a addAction:[UIAlertAction actionWithTitle:@"Huỷ" style:UIAlertActionStyleCancel handler:nil]];[self presentViewController:a animated:YES completion:nil];
}
-(NSInteger)tableView:(UITableView*)t numberOfRowsInSection:(NSInteger)s{return filtered.count;}
-(UITableViewCell*)tableView:(UITableView*)t cellForRowAtIndexPath:(NSIndexPath*)p {
    UITableViewCell *cell=[t dequeueReusableCellWithIdentifier:@"clip"]?:[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"clip"];
    NSDictionary *i=filtered[p.row];cell.textLabel.text=i[@"text"];cell.textLabel.numberOfLines=3;cell.imageView.image=[UIImage systemImageNamed:[i[@"pin"]boolValue]?@"pin.fill":@"doc.on.clipboard"];cell.detailTextLabel.text=[NSDateFormatter localizedStringFromDate:[NSDate dateWithTimeIntervalSince1970:[i[@"time"]doubleValue]] dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterShortStyle];return cell;
}
-(void)tableView:(UITableView*)t didSelectRowAtIndexPath:(NSIndexPath*)p{NSString *text=filtered[p.row][@"text"];if(!_target){UIPasteboard.generalPasteboard.string=text;status.text=@"Đã chép. Đóng bảng rồi chọn Dán.";return;}[self paste:text];}
-(UISwipeActionsConfiguration*)tableView:(UITableView*)t trailingSwipeActionsConfigurationForRowAtIndexPath:(NSIndexPath*)p {
    NSDictionary *i=filtered[p.row];BOOL pin=[i[@"pin"]boolValue];
    UIContextualAction *del=[UIContextualAction contextualActionWithStyle:UIContextualActionStyleDestructive title:@"Xoá" handler:^(UIContextualAction *a,UIView *v,void(^done)(BOOL)){[self write:"DELETE FROM clips WHERE text=?1" item:i];done(YES);[self refresh];}];
    UIContextualAction *keep=[UIContextualAction contextualActionWithStyle:UIContextualActionStyleNormal title:pin?@"Bỏ ghim":@"Ghim" handler:^(UIContextualAction *a,UIView *v,void(^done)(BOOL)){[self saveItem:@{@"text":i[@"text"],@"pin":@(!pin),@"time":@(NSDate.date.timeIntervalSince1970)}];done(YES);[self refresh];}];
    UISwipeActionsConfiguration *c=[UISwipeActionsConfiguration configurationWithActions:@[del,keep]];c.performsFirstActionWithFullSwipe=NO;return c;
}
-(void)buildTranslation {
    src=0;dst=1;cache=[NSCache new];cache.countLimit=24;
    NSURLSessionConfiguration *cfg=NSURLSessionConfiguration.ephemeralSessionConfiguration;cfg.timeoutIntervalForRequest=10;cfg.HTTPCookieStorage=nil;cfg.URLCache=nil;
    session=[NSURLSession sessionWithConfiguration:cfg];
    from=[self button:@"" icon:@"chevron.down" action:nil];to=[self button:@"" icon:@"chevron.down" action:nil];
    UIButton *swap=[self button:@"" icon:@"arrow.left.arrow.right" action:@selector(swap)];
    UIStackView *pair=[[UIStackView alloc]initWithArrangedSubviews:@[from,swap,to]];pair.spacing=6;[from.widthAnchor constraintEqualToAnchor:to.widthAnchor].active=YES;[swap.widthAnchor constraintEqualToConstant:50].active=YES;[stack addArrangedSubview:pair];
    source=[UITextView new];output=[UITextView new];output.editable=NO;source.delegate=self;
    for(UITextView *v in @[source,output]){v.layer.cornerRadius=14;v.backgroundColor=UIColor.secondarySystemGroupedBackgroundColor;v.font=[UIFont systemFontOfSize:17];v.textContainerInset=UIEdgeInsetsMake(12,10,12,10);[stack addArrangedSubview:v];}
    [source.heightAnchor constraintEqualToAnchor:output.heightAnchor].active=YES;
    if([_target conformsToProtocol:@protocol(UITextInput)]){
        id<UITextInput> f=(id)_target;UITextRange *r=f.selectedTextRange;
        if(r&&!r.empty){selected=[f textInRange:r];startOffset=[f offsetFromPosition:f.beginningOfDocument toPosition:r.start];endOffset=[f offsetFromPosition:f.beginningOfDocument toPosition:r.end];source.text=selected;}
    }
    insert=[self button:@"Chèn" icon:@"arrow.down" action:@selector(useResult)];copyButton=[self button:@"Chép" icon:@"doc.on.doc" action:@selector(copyResult)];
    if(!source.text.length)[stack insertArrangedSubview:[self button:@"Dán văn bản đã sao chép" icon:@"doc.on.clipboard" action:@selector(readCopied)] atIndex:2];
    [self row:@[[self button:@"Dịch" icon:@"globe" action:@selector(send)],copyButton,insert]];[self menus];
}
-(void)readCopied {
    NSString *text=UIPasteboard.generalPasteboard.string;
    if(!text.length){status.text=@"Chưa có chữ hoặc chưa cấp quyền dán.";return;}
    source.text=text;[self textViewDidChange:source];
}
-(void)menus {
    __weak typeof(self) weak=self;
    for(UIButton *b in @[from,to]){
        BOOL left=b==from;NSInteger index=left?src:dst;NSMutableArray *actions=[NSMutableArray array];
        for(NSInteger n=left?0:1;n<names().count;n++){
            UIAction *a=[UIAction actionWithTitle:names()[n] image:nil identifier:nil handler:^(UIAction *x){LVCToolsSheet *k=weak;if(!k)return;if(n==(left?k->dst:k->src)){if(!k->src){k->src=n;k->dst=n==1?2:1;[k menus];}else [k swap];return;}if(left)k->src=n;else k->dst=n;[k menus];}];
            if(n==index)a.state=UIMenuElementStateOn;[actions addObject:a];
        }
        UIButtonConfiguration *cfg=b.configuration;cfg.title=names()[index];b.configuration=cfg;b.menu=[UIMenu menuWithChildren:actions];b.showsMenuAsPrimaryAction=YES;
    }
    [self textViewDidChange:source];
}
-(void)swap{NSInteger old=src?: (dst==1?2:1);src=dst;dst=old;if(output.text.length)source.text=output.text;[self menus];}
-(void)useResult{[self paste:output.text];}
-(void)copyResult{UIPasteboard.generalPasteboard.string=output.text;status.text=@"Đã sao chép bản dịch.";}
-(void)textViewDidChange:(UITextView*)v {
    [task cancel];generation++;output.text=@"";insert.enabled=copyButton.enabled=NO;
    status.text=[NSString stringWithFormat:@"%lu/1500 byte · Bấm Dịch sẽ gửi ô trên đến Google Dịch. Không nhập thông tin riêng tư.",(unsigned long)[source.text lengthOfBytesUsingEncoding:NSUTF8StringEncoding]];
}
-(void)send {
    [self textViewDidChange:source];NSString *s=source.text;
    if(!s.length||[s lengthOfBytesUsingEncoding:NSUTF8StringEncoding]>1500){status.text=@"Nhập từ 1 đến 1500 byte ở ô trên.";return;}
    [source resignFirstResponder];NSUInteger ticket=generation;status.text=@"Đang dịch qua Google Dịch…";
    NSArray *key=@[@(src),@(dst),s];NSString *hit=[cache objectForKey:key];
    if(hit){output.text=hit;copyButton.enabled=YES;insert.enabled=eligible(_target);status.text=@"Bản dịch trong phiên này.";return;}
    NSURLComponents *c=[NSURLComponents componentsWithString:@"https://translate.googleapis.com/translate_a/single"];
    c.queryItems=@[[NSURLQueryItem queryItemWithName:@"client" value:@"gtx"],[NSURLQueryItem queryItemWithName:@"dt" value:@"t"],[NSURLQueryItem queryItemWithName:@"sl" value:languages()[src]],[NSURLQueryItem queryItemWithName:@"tl" value:languages()[dst]],[NSURLQueryItem queryItemWithName:@"q" value:s]];
    c.percentEncodedQuery=[c.percentEncodedQuery stringByReplacingOccurrencesOfString:@"+" withString:@"%2B"];
    __weak typeof(self) weak=self;
    task=[session dataTaskWithURL:c.URL completionHandler:^(NSData *d,NSURLResponse *r,NSError *err){
        id obj=d?[NSJSONSerialization JSONObjectWithData:d options:0 error:nil]:nil;
        id parts=[obj isKindOfClass:NSArray.class]?[obj firstObject]:nil;
        NSMutableString *text=[NSMutableString string];
        if([parts isKindOfClass:NSArray.class])for(id part in parts)if([part isKindOfClass:NSArray.class]&&[[part firstObject] isKindOfClass:NSString.class])[text appendString:[part firstObject]];
        BOOL ok=text.length&&[(NSHTTPURLResponse*)r statusCode]==200;
        dispatch_async(dispatch_get_main_queue(),^{LVCToolsSheet *k=weak;if(!k||ticket!=k->generation)return;
            k->status.text=ok?@"Kiểm tra bản dịch trước khi chèn.":err?@"Lỗi mạng. Bấm Dịch để thử lại.":@"Google Dịch không trả bản dịch. Kiểm tra cặp ngôn ngữ hoặc hạn mức.";
            if(ok)[k->cache setObject:text.copy forKey:key];
            k->output.text=ok?text:@"";k->copyButton.enabled=ok;k->insert.enabled=ok&&eligible(k.target);
        });
    }];task.priority=NSURLSessionTaskPriorityHigh;[task resume];
}
@end
static void showTools(BOOL clips,UIView<UIKeyInput> *field){
    if(active||!field.window)return;
    if(field&&(!eligible(field)||!field.isFirstResponder))return;
    UIViewController *vc=field.window.rootViewController;while(vc.presentedViewController)vc=vc.presentedViewController;
    if(!vc||vc.isBeingDismissed||[vc isKindOfClass:UIAlertController.class])return;
    LVCToolsSheet *sheet=[LVCToolsSheet new];sheet.target=field;sheet.clips=clips;active=sheet;
    sheet.sheetPresentationController.prefersGrabberVisible=YES;
    [sheet loadViewIfNeeded];[vc presentViewController:sheet animated:YES completion:nil];
}
@interface LVCKeyRow:UIInputView
@end
@implementation LVCKeyRow
@end
static void refresh(void){
    if(active||UIApplication.sharedApplication.applicationState!=UIApplicationStateActive)return;
    current=nil;[UIApplication.sharedApplication sendAction:@selector(lvc38_currentInput:) to:nil from:nil forEvent:nil];
    if(![current isKindOfClass:UIView.class]||![current respondsToSelector:@selector(setInputAccessoryView:)]||current.inputAccessoryView||!eligible(current))return;
    __weak UIView<UIKeyInput> *field=(id)current;
    if(!field.window||!field.isFirstResponder)return;
    LVCKeyRow *row=[[LVCKeyRow alloc]initWithFrame:CGRectMake(0,0,field.window.bounds.size.width,40) inputViewStyle:UIInputViewStyleKeyboard];
    row.autoresizingMask=UIViewAutoresizingFlexibleWidth;
    UIStackView *icons=[[UIStackView alloc]initWithFrame:row.bounds];icons.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    icons.distribution=UIStackViewDistributionFillEqually;[row addSubview:icons];
    NSArray *symbols=@[@"character.book.closed",@"doc.on.clipboard",@"chevron.left",@"chevron.right",@"keyboard.chevron.compact.down"];
    NSArray *labels=@[@"Dịch",@"Bộ nhớ tạm",@"Sang trái",@"Sang phải",@"Ẩn bàn phím"];
    for(int i=0;i<5;i++){
        UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];b.accessibilityLabel=labels[i];b.tintColor=UIColor.labelColor;
        UIImageSymbolConfiguration *config=[UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightMedium];
        [b setImage:[UIImage systemImageNamed:symbols[i] withConfiguration:config]?:[UIImage systemImageNamed:@"globe"] forState:0];
        [b addAction:[UIAction actionWithHandler:^(UIAction *a){
            UIView<UIKeyInput> *f=field;if(!f.isFirstResponder||!eligible(f))return;
            if(i<2){showTools(i==1,f);return;}
            if(i==4){[f resignFirstResponder];return;}
            if(![f conformsToProtocol:@protocol(UITextInput)])return;
            id<UITextInput> input=(id)f;UITextRange *range=input.selectedTextRange;if(!range||input.markedTextRange)return;
            UITextPosition *p=i==2?range.start:range.end;
            if(range.empty)p=[input positionFromPosition:p offset:i==2?-1:1];
            if(p)input.selectedTextRange=[input textRangeFromPosition:p toPosition:p];
        }] forControlEvents:UIControlEventTouchUpInside];[icons addArrangedSubview:b];
    }
    [(id)field setInputAccessoryView:row];[field reloadInputViews];
}
// Keep the application's own Copy menu and gesture recognizers intact.
static char pressKey;
@interface LVCTranslatePress:NSObject<UIGestureRecognizerDelegate>
@property(nonatomic,weak) UIView *candidate;
@property(nonatomic,weak) UIWindow *window;
@property(nonatomic,strong) UIButton *badge;
@property(nonatomic) NSUInteger epoch;
@end
@implementation LVCTranslatePress
-(BOOL)gestureRecognizer:(UIGestureRecognizer*)g shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer*)other{return YES;}
-(BOOL)gestureRecognizer:(UIGestureRecognizer*)g shouldReceiveTouch:(UITouch*)touch {
    if(active||touch.window!=_window)return NO;
    UIView *hit=touch.view;_candidate=nil;
    for(UIView *v=hit;v;v=v.superview){
        if([v isKindOfClass:UIButton.class]||[v isKindOfClass:UISlider.class])return NO;
        if([v conformsToProtocol:@protocol(UITextInput)]){if(!eligible(v))return NO;_candidate=v;break;}
    }
    return YES;
}
-(void)hideOnBackground:(NSNotification*)note{[self hide];}
-(void)hide{[_badge removeFromSuperview];_badge=nil;_epoch++;}
-(void)translate {
    UIWindow *w=_window;UIView *v=_candidate;[self hide];
    if(!w.isKeyWindow||active||(v&&!eligible(v)))return;
    UIViewController *vc=w.rootViewController;while(vc.presentedViewController)vc=vc.presentedViewController;
    if(!vc||vc.isBeingDismissed||[vc isKindOfClass:UIAlertController.class])return;
    LVCToolsSheet *sheet=[LVCToolsSheet new];sheet.target=(id)v;active=sheet;
    // Capture the current selection only after the explicit Translate tap.
    [sheet loadViewIfNeeded];
    [vc presentViewController:sheet animated:YES completion:nil];
}
-(void)pressed:(UILongPressGestureRecognizer*)g{
    UIWindow *w=_window;if(g.state!=UIGestureRecognizerStateEnded||active||!w.isKeyWindow)return;
    [self hide];CGPoint pt=[g locationInView:w];
    UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];_badge=b;
    UIButtonConfiguration *cfg=UIButtonConfiguration.filledButtonConfiguration;cfg.title=@"Dịch";cfg.image=[UIImage systemImageNamed:@"globe"];cfg.imagePadding=6;cfg.cornerStyle=UIButtonConfigurationCornerStyleCapsule;b.configuration=cfg;
    CGFloat bottom=MIN(w.bounds.size.height-w.safeAreaInsets.bottom,w.keyboardLayoutGuide.layoutFrame.origin.y);
    if(bottom<100)bottom=w.bounds.size.height-w.safeAreaInsets.bottom;
    CGFloat y=pt.y+75<bottom?pt.y+30:pt.y-124;
    b.frame=CGRectMake(pt.x>w.bounds.size.width/2?12:w.bounds.size.width-112,MAX(w.safeAreaInsets.top+4,MIN(bottom-44,y)),100,42);
    [b addTarget:self action:@selector(translate) forControlEvents:UIControlEventTouchUpInside];[w addSubview:b];
    NSUInteger token=_epoch;dispatch_after(dispatch_time(DISPATCH_TIME_NOW,8*NSEC_PER_SEC),dispatch_get_main_queue(),^{if(self.epoch==token)[self hide];});
}
@end
static void installPress(UIWindow *w){
    if(!w.isKeyWindow||w.windowLevel!=UIWindowLevelNormal||!w.rootViewController||objc_getAssociatedObject(w,&pressKey))return;
    LVCTranslatePress *handler=[LVCTranslatePress new];handler.window=w;
    UILongPressGestureRecognizer *g=[[UILongPressGestureRecognizer alloc]initWithTarget:handler action:@selector(pressed:)];
    g.minimumPressDuration=.5;g.allowableMovement=18;g.delegate=handler;g.cancelsTouchesInView=NO;g.delaysTouchesEnded=NO;g.delaysTouchesBegan=NO;
    objc_setAssociatedObject(w,&pressKey,handler,OBJC_ASSOCIATION_RETAIN_NONATOMIC);[w addGestureRecognizer:g];
    [NSNotificationCenter.defaultCenter addObserver:handler selector:@selector(hideOnBackground:) name:UIApplicationWillResignActiveNotification object:nil];
}

__attribute__((constructor))static void startTools(void){dispatch_async(dispatch_get_main_queue(),^{
    NSBundle *bundle=NSBundle.mainBundle;
    if(![bundle.bundleURL.pathExtension isEqual:@"app"]||[bundle.bundleIdentifier hasPrefix:@"com.apple.springboard"]||[bundle.bundleIdentifier hasPrefix:@"com.apple.Preferences"]||[bundle.bundleIdentifier containsString:@"Keyboard"]||[bundle.bundleIdentifier containsString:@"WebKit"])return;
    NSNotificationCenter *nc=NSNotificationCenter.defaultCenter;
    [nc addObserverForName:UIWindowDidBecomeKeyNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){installPress(n.object);}];
    for(UIScene *scene in UIApplication.sharedApplication.connectedScenes)if([scene isKindOfClass:UIWindowScene.class])installPress(((UIWindowScene*)scene).keyWindow);
    for(NSString *name in @[UIApplicationDidBecomeActiveNotification,UIKeyboardDidChangeFrameNotification,UIKeyboardDidShowNotification,UITextFieldTextDidBeginEditingNotification,UITextViewTextDidBeginEditingNotification]){
        [nc addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){dispatch_async(dispatch_get_main_queue(),^{refresh();});}];
    }
    for(NSString *name in @[UITextFieldTextDidEndEditingNotification,UITextViewTextDidEndEditingNotification]){
        [nc addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
            UIResponder *f=n.object;if([f isKindOfClass:UIView.class]&&[f.inputAccessoryView isKindOfClass:LVCKeyRow.class])[(id)f setInputAccessoryView:nil];
        }];
    }
});}
