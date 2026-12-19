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
@property(nonatomic) BOOL clips,docked;
-(void)draftChanged;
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
    if(_docked){cfg=UIButtonConfiguration.plainButtonConfiguration;cfg.buttonSize=UIButtonConfigurationSizeSmall;cfg.contentInsets=NSDirectionalEdgeInsetsMake(1,3,1,3);cfg.baseForegroundColor=UIColor.labelColor;}
    cfg.title=label;cfg.image=[UIImage systemImageNamed:icon];cfg.imagePadding=5;cfg.cornerStyle=UIButtonConfigurationCornerStyleMedium;b.configuration=cfg;
    b.titleLabel.adjustsFontSizeToFitWidth=YES;if(action)[b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];return b;
}
-(void)row:(NSArray*)buttons {
    UIStackView *r=[[UIStackView alloc]initWithArrangedSubviews:buttons];r.spacing=8;r.distribution=UIStackViewDistributionFillEqually;[stack addArrangedSubview:r];[r.heightAnchor constraintEqualToConstant:_docked?34:44].active=YES;
}
-(void)compact {
    stack.spacing=2;self.view.backgroundColor=UIColor.clearColor;
    [NSLayoutConstraint activateConstraints:@[[stack.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:6],[stack.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-6],[stack.topAnchor constraintEqualToAnchor:self.view.topAnchor constant:2],[stack.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor constant:-2]]];
    status=[UILabel new];status.font=[UIFont systemFontOfSize:11];status.textColor=UIColor.secondaryLabelColor;status.adjustsFontSizeToFitWidth=YES;status.minimumScaleFactor=.8;
    UIButton *close=[self button:@"" icon:@"chevron.down" action:@selector(close)];
    if(_clips)[self buildClips];else [self buildTranslation];
    UIStackView *top=(id)stack.arrangedSubviews.firstObject;
    if(!top){[stack addArrangedSubview:close];[stack addArrangedSubview:status];return;}
    [top addArrangedSubview:close];[top.heightAnchor constraintEqualToConstant:36].active=YES;
    [close.widthAnchor constraintEqualToConstant:34].active=YES;top.spacing=1;
    if(_clips){
        UIStackView *actions=(id)stack.arrangedSubviews[1];[actions removeFromSuperview];[search removeFromSuperview];
        for(UIButton *b in actions.arrangedSubviews.copy){[b removeFromSuperview];UIButtonConfiguration *cfg=b.configuration;b.accessibilityLabel=cfg.title;cfg.title=nil;b.configuration=cfg;[top insertArrangedSubview:b atIndex:0];[b.widthAnchor constraintEqualToConstant:37].active=YES;}
        table.keyboardDismissMode=UIScrollViewKeyboardDismissModeNone;table.rowHeight=38;table.backgroundColor=UIColor.clearColor;
    }else{
        [source removeFromSuperview];output.selectable=NO;output.textContainerInset=UIEdgeInsetsMake(4,5,4,5);output.font=[UIFont systemFontOfSize:15];output.backgroundColor=UIColor.clearColor;
        UIStackView *actions=(id)stack.arrangedSubviews.lastObject;[actions removeFromSuperview];
        UIButton *paste=[self button:@"" icon:@"doc.on.clipboard" action:@selector(readCopied)];paste.accessibilityLabel=@"Dán";
        NSArray *buttons=[@[paste] arrayByAddingObjectsFromArray:actions.arrangedSubviews.copy];
        for(UIButton *b in buttons){[b removeFromSuperview];UIButtonConfiguration *cfg=b.configuration;if(cfg.title.length)b.accessibilityLabel=cfg.title;cfg.title=nil;b.configuration=cfg;[top insertArrangedSubview:b atIndex:top.arrangedSubviews.count-1];[b.widthAnchor constraintEqualToConstant:35].active=YES;}
        for(UIButton *b in @[from,to]){UIButtonConfiguration *cfg=b.configuration;cfg.image=nil;b.configuration=cfg;}
        [self draftChanged];
    }
    [stack addArrangedSubview:status];[status.heightAnchor constraintEqualToConstant:14].active=YES;

}
-(void)draftChanged {
    if(_clips||!eligible(_target)||![_target conformsToProtocol:@protocol(UITextInput)])return;
    id<UITextInput> f=(id)_target;UITextRange *r=f.selectedTextRange;
    if(!r||r.empty){if([f offsetFromPosition:f.beginningOfDocument toPosition:f.endOfDocument]>1500){selected=nil;source.text=@"";[self textViewDidChange:source];output.text=@"Hãy chọn đoạn ngắn hơn để dịch";return;}r=[f textRangeFromPosition:f.beginningOfDocument toPosition:f.endOfDocument];}
    if(!r)return;
    selected=[f textInRange:r];startOffset=[f offsetFromPosition:f.beginningOfDocument toPosition:r.start];endOffset=[f offsetFromPosition:f.beginningOfDocument toPosition:r.end];
    source.text=selected;[self textViewDidChange:source];
}
-(UIViewController*)presenter {
    if(!_docked)return self;UIViewController *v=_target.window.rootViewController;while(v.presentedViewController)v=v.presentedViewController;return v;
}
-(void)viewDidLoad {
    [super viewDidLoad];self.view.backgroundColor=UIColor.systemGroupedBackgroundColor;
    stack=[UIStackView new];stack.axis=UILayoutConstraintAxisVertical;stack.spacing=10;stack.translatesAutoresizingMaskIntoConstraints=NO;[self.view addSubview:stack];
    if(_docked){[self compact];return;}
    UILayoutGuide *safe=self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[[stack.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:16],[stack.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-16],[stack.topAnchor constraintEqualToAnchor:safe.topAnchor constant:16],[stack.bottomAnchor constraintEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor constant:-8]]];
    UILabel *title=[UILabel new];title.font=[UIFont boldSystemFontOfSize:24];title.text=_clips?@"Bộ nhớ tạm":@"Dịch văn bản";
    UIStackView *header=[[UIStackView alloc]initWithArrangedSubviews:@[title,[self button:@"" icon:@"xmark" action:@selector(close)]]];[stack addArrangedSubview:header];
    status=[UILabel new];status.font=[UIFont systemFontOfSize:13];status.numberOfLines=2;status.textColor=UIColor.secondaryLabelColor;
    if(_clips)[self buildClips];else [self buildTranslation];
    [stack addArrangedSubview:status];
}
-(void)close{if(_docked){[(id)_target setInputAccessoryView:nil];refresh();return;}[self dismissViewControllerAnimated:YES completion:nil];}
-(void)viewDidDisappear:(BOOL)animated{[super viewDidDisappear:animated];[task cancel];generation++;if(active==self){active=nil;dispatch_async(dispatch_get_main_queue(),^{if(self.target.isFirstResponder)refresh();});}}
-(void)paste:(NSString*)value {
    UIView<UIKeyInput> *field=_target;
    if(!value.length||!field.window||!eligible(field)){status.text=@"Ô nhập không còn khả dụng. Hãy sao chép thay thế.";return;}
    if(_docked){
        if(!field.isFirstResponder)return;
        if(selected.length&&[field conformsToProtocol:@protocol(UITextInput)]){
            id<UITextInput> f=(id)field;UITextPosition *a=[f positionFromPosition:f.beginningOfDocument offset:startOffset],*b=[f positionFromPosition:f.beginningOfDocument offset:endOffset];
            UITextRange *r=a&&b?[f textRangeFromPosition:a toPosition:b]:nil;
            if(!r||![[f textInRange:r]isEqual:selected]){status.text=@"Nội dung đã đổi, dịch lại nhé.";return;}f.selectedTextRange=r;
        }
        [field insertText:value];[self close];return;
    }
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
            [alert addAction:[UIAlertAction actionWithTitle:@"Áp dụng" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a){apply();}]];[[k presenter] presentViewController:alert animated:YES completion:nil];
        }];
        if(ttl==seconds){a.state=UIMenuElementStateOn;UIButtonConfiguration *cfg=expiry.configuration;cfg.title=_docked?labels[i]:seconds?[@"Tự xoá sau " stringByAppendingString:labels[i]]:labels[i];expiry.configuration=cfg;}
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
    if(_docked){status.text=filtered.count?@"Chạm để dán · Vuốt để ghim hoặc xoá":@"Bấm + để lưu nội dung đã sao chép";return;}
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
    [a addAction:[UIAlertAction actionWithTitle:@"Huỷ" style:UIAlertActionStyleCancel handler:nil]];[[self presenter] presentViewController:a animated:YES completion:nil];
}
-(NSInteger)tableView:(UITableView*)t numberOfRowsInSection:(NSInteger)s{return filtered.count;}
-(UITableViewCell*)tableView:(UITableView*)t cellForRowAtIndexPath:(NSIndexPath*)p {
    UITableViewCell *cell=[t dequeueReusableCellWithIdentifier:@"clip"]?:[[UITableViewCell alloc]initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"clip"];
    NSDictionary *i=filtered[p.row];if(_docked)cell.backgroundColor=UIColor.clearColor;cell.textLabel.text=i[@"text"];cell.textLabel.numberOfLines=_docked?1:3;cell.imageView.image=[UIImage systemImageNamed:[i[@"pin"]boolValue]?@"pin.fill":@"doc.on.clipboard"];cell.detailTextLabel.text=_docked?nil:[NSDateFormatter localizedStringFromDate:[NSDate dateWithTimeIntervalSince1970:[i[@"time"]doubleValue]] dateStyle:NSDateFormatterShortStyle timeStyle:NSDateFormatterShortStyle];return cell;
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
    if(!_docked)[source.heightAnchor constraintEqualToAnchor:output.heightAnchor].active=YES;
    if([_target conformsToProtocol:@protocol(UITextInput)]){
        id<UITextInput> f=(id)_target;UITextRange *r=f.selectedTextRange;
        if(r&&!r.empty){selected=[f textInRange:r];startOffset=[f offsetFromPosition:f.beginningOfDocument toPosition:r.start];endOffset=[f offsetFromPosition:f.beginningOfDocument toPosition:r.end];source.text=selected;}
    }
    insert=[self button:@"Chèn" icon:@"arrow.down" action:@selector(useResult)];copyButton=[self button:@"Chép" icon:@"doc.on.doc" action:@selector(copyResult)];
    if(!_docked&&!source.text.length)[stack insertArrangedSubview:[self button:@"Dán văn bản đã sao chép" icon:@"doc.on.clipboard" action:@selector(readCopied)] atIndex:2];
    [self row:@[[self button:@"Dịch" icon:@"globe" action:@selector(send)],copyButton,insert]];[self menus];
}
-(void)readCopied {
    NSString *text=UIPasteboard.generalPasteboard.string;
    if(!text.length){status.text=@"Chưa có chữ hoặc chưa cấp quyền dán.";return;}
    selected=nil;source.text=text;[self textViewDidChange:source];
}
-(void)menus {
    __weak typeof(self) weak=self;
    for(UIButton *b in @[from,to]){
        BOOL left=b==from;NSInteger index=left?src:dst;NSMutableArray *actions=[NSMutableArray array];
        for(NSInteger n=left?0:1;n<names().count;n++){
            UIAction *a=[UIAction actionWithTitle:names()[n] image:nil identifier:nil handler:^(UIAction *x){LVCToolsSheet *k=weak;if(!k)return;if(n==(left?k->dst:k->src)){if(!k->src){k->src=n;k->dst=n==1?2:1;[k menus];}else [k swap];return;}if(left)k->src=n;else k->dst=n;[k menus];}];
            if(n==index)a.state=UIMenuElementStateOn;[actions addObject:a];
        }
        UIButtonConfiguration *cfg=b.configuration;cfg.title=_docked?(index?[languages()[index] uppercaseString]:@"Auto"):names()[index];b.configuration=cfg;b.menu=[UIMenu menuWithChildren:actions];b.showsMenuAsPrimaryAction=YES;
    }
    [self textViewDidChange:source];
}
-(void)swap{NSInteger old=src?: (dst==1?2:1);src=dst;dst=old;if(output.text.length)source.text=output.text;[self menus];}
-(void)useResult{[self paste:output.text];}
-(void)copyResult{UIPasteboard.generalPasteboard.string=output.text;status.text=@"Đã sao chép bản dịch.";}
-(void)textViewDidChange:(UITextView*)v {
    [task cancel];generation++;output.text=@"";insert.enabled=copyButton.enabled=NO;
    if(_docked){output.text=source.text.length?source.text:@"Gõ vào ô chat hoặc bấm Dán";status.text=@"🌐 Dịch qua Google · ↓ Chèn bản dịch";return;}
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
@interface LVCKeyRow:UIInputView
@property(nonatomic,strong) LVCToolsSheet *panel;
@property(nonatomic,weak) UIView<UIKeyInput> *field;
@property(nonatomic,strong) NSArray<UIButton*> *words;
@property(nonatomic,strong) UITextChecker *checker;
@end
@implementation LVCKeyRow
-(void)theme {
    NSInteger mode=[NSUserDefaults.standardUserDefaults integerForKey:@"vn.lvc38.theme"];
    self.overrideUserInterfaceStyle=mode==1?UIUserInterfaceStyleLight:mode==2?UIUserInterfaceStyleDark:_field.keyboardAppearance==UIKeyboardAppearanceDark?UIUserInterfaceStyleDark:_field.keyboardAppearance==UIKeyboardAppearanceLight?UIUserInterfaceStyleLight:UIUserInterfaceStyleUnspecified;
    self.backgroundColor=mode==2?UIColor.blackColor:mode==1?UIColor.whiteColor:UIColor.clearColor;
}
-(UIMenu*)utilities {
    __weak typeof(self) weak=self;NSMutableArray *actions=[NSMutableArray array];
    NSArray *titles=@[@"Chọn tất cả",@"Sao chép phần chọn",@"Sang trái",@"Sang phải",@"Ẩn bàn phím"];
    NSArray *symbols=@[@"selection.pin.in.out",@"doc.on.doc",@"arrow.left",@"arrow.right",@"keyboard.chevron.compact.down"];
    for(int i=0;i<5;i++){
        [actions addObject:[UIAction actionWithTitle:titles[i] image:[UIImage systemImageNamed:symbols[i]] identifier:nil handler:^(UIAction *a){
            UIView *v=weak.field;if(!eligible(v)||!v.isFirstResponder)return;
            if(i==4){[v resignFirstResponder];return;}
            if(![v conformsToProtocol:@protocol(UITextInput)])return;
            id<UITextInput> f=(id)v;UITextRange *r=f.selectedTextRange;if(!r||f.markedTextRange)return;
            if(!i)f.selectedTextRange=[f textRangeFromPosition:f.beginningOfDocument toPosition:f.endOfDocument];
            else if(i==1){if(!r.empty)UIPasteboard.generalPasteboard.string=[f textInRange:r];}
            else {UITextPosition *p=i==2?r.start:r.end;if(r.empty)p=[f positionFromPosition:p offset:i==2?-1:1];if(p)f.selectedTextRange=[f textRangeFromPosition:p toPosition:p];}
            [weak predict];
        }]];
    }
    NSMutableArray *colors=[NSMutableArray array];for(int i=0;i<3;i++){
        UIAction *a=[UIAction actionWithTitle:@[@"Theo bàn phím",@"Trắng",@"OLED đen"][i] image:nil identifier:nil handler:^(UIAction *a){[NSUserDefaults.standardUserDefaults setInteger:i forKey:@"vn.lvc38.theme"];[weak theme];}];
        if([NSUserDefaults.standardUserDefaults integerForKey:@"vn.lvc38.theme"]==i)a.state=UIMenuElementStateOn;[colors addObject:a];
    }
    [actions addObject:[UIMenu menuWithTitle:@"Màu thanh phím" image:[UIImage systemImageNamed:@"paintpalette"] identifier:nil options:UIMenuOptionsSingleSelection children:colors]];
    return [UIMenu menuWithChildren:actions];
}
-(void)open:(BOOL)clips {
    UIView<UIKeyInput> *field=_field;if(!field.isFirstResponder||!eligible(field))return;
    LVCKeyRow *row=[[LVCKeyRow alloc]initWithFrame:CGRectMake(0,0,self.bounds.size.width,clips?128:94) inputViewStyle:UIInputViewStyleKeyboard];
    row.autoresizingMask=UIViewAutoresizingFlexibleWidth;row.field=field;[row theme];
    LVCToolsSheet *panel=[LVCToolsSheet new];panel.docked=YES;panel.clips=clips;panel.target=field;row.panel=panel;
    panel.view.frame=row.bounds;panel.view.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;[row addSubview:panel.view];
    [(id)field setInputAccessoryView:row];[field reloadInputViews];
}
-(NSString*)prefix {
    if(!eligible(_field)||![_field conformsToProtocol:@protocol(UITextInput)])return nil;
    id<UITextInput> f=(id)_field;UITextRange *r=f.selectedTextRange;if(!r||!r.empty||f.markedTextRange)return nil;
    UITextPosition *p=[f positionFromPosition:r.start offset:-24]?:f.beginningOfDocument;
    NSString *s=[f textInRange:[f textRangeFromPosition:p toPosition:r.start]];
    return [s componentsSeparatedByCharactersInSet:NSCharacterSet.letterCharacterSet.invertedSet].lastObject;
}
-(void)predict {
    NSString *word=[self prefix];NSMutableOrderedSet *matches=[NSMutableOrderedSet orderedSet];
    if(word.length){
        NSString *lang=[_field.textInputMode.primaryLanguage hasPrefix:@"en"]?@"en_US":@"vi_VN";
        if(!_checker)_checker=[UITextChecker new];
        NSArray *results=[_checker completionsForPartialWordRange:NSMakeRange(0,word.length) inString:word language:lang];
        for(NSString *s in results)if(s.length>word.length&&[s.lowercaseString hasPrefix:word.lowercaseString]){[matches addObject:s];if(matches.count==2)break;}
        for(NSString *s in [@"xin chào cảm ơn không được đang đến rồi mình bạn ngày mai hôm nay buổi tối sáng nhắn tin chưa cũng muốn thích làm việc đi chơi được thôi nhé nào nhiều rất người biết tiếng Việt dịch bàn phím điện thoại thời gian giờ tốt đẹp vui vẻ hello thanks thank you good morning night please how what when where with would" componentsSeparatedByString:@" "]){
            if(matches.count>=2)break;
            if(s.length>word.length&&[s rangeOfString:word options:NSAnchoredSearch|NSCaseInsensitiveSearch|NSDiacriticInsensitiveSearch].location==0)[matches addObject:s];
        }
    }else if(word){[matches addObjectsFromArray:@[@"Mình",@"Bạn"]];}
    for(int i=0;i<_words.count;i++){UIButton *b=_words[i];b.accessibilityValue=word;[b setTitle:i<matches.count?matches[i]:@"" forState:0];b.enabled=i<matches.count;}
}
-(void)accept:(UIButton*)b {
    NSString *word=[self prefix];if(!word||![word isEqual:b.accessibilityValue]||!b.currentTitle.length)return;
    id<UITextInput> f=(id)_field;UITextPosition *end=f.selectedTextRange.start,*start=[f positionFromPosition:end offset:-(NSInteger)word.length];if(!start)return;
    NSString *text=[b.currentTitle stringByAppendingString:@" "];
    [f replaceRange:[f textRangeFromPosition:start toPosition:end] withText:text];[self predict];
}
@end
static void refresh(void){
    if(active||UIApplication.sharedApplication.applicationState!=UIApplicationStateActive)return;
    current=nil;[UIApplication.sharedApplication sendAction:@selector(lvc38_currentInput:) to:nil from:nil forEvent:nil];
    if(![current isKindOfClass:UIView.class]||![current respondsToSelector:@selector(setInputAccessoryView:)]||current.inputAccessoryView||!eligible(current))return;
    __weak UIView<UIKeyInput> *field=(id)current;
    if(!field.window||!field.isFirstResponder)return;
    LVCKeyRow *row=[[LVCKeyRow alloc]initWithFrame:CGRectMake(0,0,field.window.bounds.size.width,38) inputViewStyle:UIInputViewStyleKeyboard];
    row.field=field;[row theme];row.autoresizingMask=UIViewAutoresizingFlexibleWidth;
    UIStackView *icons=[[UIStackView alloc]initWithFrame:row.bounds];icons.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;[row addSubview:icons];
    __weak LVCKeyRow *weak=row;NSMutableArray *words=[NSMutableArray array];
    for(int i=0;i<5;i++){
        UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];b.tintColor=UIColor.labelColor;[icons addArrangedSubview:b];
        if(i==1||i==2){[words addObject:b];b.titleLabel.font=[UIFont systemFontOfSize:16 weight:UIFontWeightMedium];b.titleLabel.lineBreakMode=NSLineBreakByTruncatingTail;[b addTarget:row action:@selector(accept:) forControlEvents:UIControlEventTouchUpInside];continue;}
        [b.widthAnchor constraintEqualToConstant:46].active=YES;
        [b setImage:[UIImage systemImageNamed:i==0?@"character.book.closed":i==3?@"doc.on.clipboard":@"keyboard.chevron.compact.down"] forState:0];
        b.accessibilityLabel=i==0?@"Dịch":i==3?@"Bộ nhớ tạm":@"Ẩn bàn phím";
        if(i==4){b.accessibilityLabel=@"Tiện ích";[b setImage:[UIImage systemImageNamed:@"ellipsis.circle"] forState:0];b.menu=[row utilities];b.showsMenuAsPrimaryAction=YES;continue;}
        [b addAction:[UIAction actionWithHandler:^(UIAction *a){[weak open:i==3];}] forControlEvents:UIControlEventTouchUpInside];
    }
    UIView *divider=[[UIView alloc]initWithFrame:CGRectMake(0,9,0.5,20)];divider.backgroundColor=UIColor.separatorColor;divider.userInteractionEnabled=NO;[words[1] addSubview:divider];
    row.words=words;[row.words.firstObject.widthAnchor constraintEqualToAnchor:row.words.lastObject.widthAnchor].active=YES;
    [(id)field setInputAccessoryView:row];[field reloadInputViews];[row predict];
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
    if([v.inputAccessoryView isKindOfClass:LVCKeyRow.class]){[(LVCKeyRow*)v.inputAccessoryView open:NO];return;}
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
    for(NSString *name in @[UITextFieldTextDidChangeNotification,UITextViewTextDidChangeNotification]){
        [nc addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
            UIResponder *f=n.object;if(![f isKindOfClass:UIView.class]||![f.inputAccessoryView isKindOfClass:LVCKeyRow.class])return;
            LVCKeyRow *row=(id)f.inputAccessoryView;if(row.panel)[row.panel draftChanged];else [row predict];
        }];
    }
    for(NSString *name in @[UITextFieldTextDidEndEditingNotification,UITextViewTextDidEndEditingNotification]){
        [nc addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
            UIResponder *f=n.object;if([f isKindOfClass:UIView.class]&&[f.inputAccessoryView isKindOfClass:LVCKeyRow.class])[(id)f setInputAccessoryView:nil];
        }];
    }
});}
