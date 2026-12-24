#import <Cocoa/Cocoa.h>
#import <CoreGraphics/CoreGraphics.h>
#import <float.h>
#import <mach/mach.h>
#import <sys/mount.h>

#import "Localization.h"
#import "manager.h"

static const CGFloat kWidgetGap = 8;
static Manager *sharedManager;

static Manager *taskManager(void) {
    if (!sharedManager) sharedManager = [Manager new];
    return sharedManager;
}

@interface Panel : NSView
@end
@implementation Panel {
    mach_port_t host;
    host_cpu_load_info_data_t previous;
    BOOL sampled;
    double values[3], memory, capacity, nextDisk;
    NSTimer *timer;
    BOOL editing;
    id keyMonitor;
}
- (void)refresh {
    if (!(self.window.occlusionState & NSWindowOcclusionStateVisible)) { sampled=NO; return; }
    host_cpu_load_info_data_t cpu;
    mach_msg_type_number_t count=HOST_CPU_LOAD_INFO_COUNT;
    if(host_statistics(host,HOST_CPU_LOAD_INFO,(host_info_t)&cpu,&count)==KERN_SUCCESS){
        uint64_t total=0,idle=0;
        for(int i=0;i<CPU_STATE_MAX;i++){
            uint32_t delta=cpu.cpu_ticks[i]-previous.cpu_ticks[i];
            total+=delta;
            if(i==CPU_STATE_IDLE) idle=delta;
        }
        values[0]=sampled && total ? 1.-(double)idle/total : -1;
        previous=cpu; sampled=YES;
    } else values[0]=-1;
    vm_statistics64_data_t vm;
    count=HOST_VM_INFO64_COUNT;
    if(host_statistics64(host,HOST_VM_INFO64,(host_info64_t)&vm,&count)==KERN_SUCCESS){
        double pages=(double)vm.internal_page_count-vm.purgeable_count+vm.wire_count+vm.compressor_page_count;
        values[1]=fmin(1,fmax(0,pages*vm_page_size/memory));
    } else values[1]=-1;
    double now=NSProcessInfo.processInfo.systemUptime;
    if(now>=nextDisk){
        struct statfs disk;
        if(statfs("/System/Volumes/Data",&disk)==0 && disk.f_blocks){
            capacity=(double)disk.f_blocks*disk.f_bsize;
            values[2]=1.-(double)disk.f_bavail/disk.f_blocks;
        } else values[2]=-1;
        nextDisk=now+60;
    }
    self.needsDisplay=YES;
}
- (void)visibility {
    [timer invalidate]; timer=nil; sampled=NO;
    if(self.window.occlusionState & NSWindowOcclusionStateVisible){
        [self refresh];
        timer=[NSTimer scheduledTimerWithTimeInterval:2 target:self selector:@selector(tick:) userInfo:nil repeats:YES];
        timer.tolerance=.3;
    }
}
- (void)tick:(NSTimer *)sender { [self refresh]; }
- (void)viewDidMoveToWindow {
    host=mach_host_self();
    memory=NSProcessInfo.processInfo.physicalMemory;
    for(int i=0;i<3;i++) values[i]=-1;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(changed:) name:NSWindowDidChangeOcclusionStateNotification object:self.window];
    [self visibility];
}
- (void)changed:(NSNotification *)n { [self visibility]; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (void)resetCursorRects {
    [self addCursorRect:self.bounds cursor:editing?NSCursor.openHandCursor:NSCursor.arrowCursor];
}
- (NSArray<NSValue *> *)widgetObstacles {
    NSMutableArray<NSValue *> *rects=[NSMutableArray array];
    NSArray *windows=CFBridgingRelease(CGWindowListCopyWindowInfo(kCGWindowListOptionOnScreenOnly,kCGNullWindowID));
    NSInteger ownLevel=(NSInteger)self.window.level;
    CGFloat mainHeight=NSScreen.screens.firstObject.frame.size.height;
    for(NSDictionary *w in windows){
        pid_t pid=[w[(__bridge NSString *)kCGWindowOwnerPID] intValue];
        if(pid==getpid()) continue;
        NSInteger layer=[w[(__bridge NSString *)kCGWindowLayer] integerValue];
        if(layer<=ownLevel || layer>ownLevel+16) continue;
        CGRect cg=CGRectZero;
        if(!CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)w[(__bridge NSString *)kCGWindowBounds],&cg)) continue;
        if(cg.size.width<40 || cg.size.height<40) continue;
        NSRect rect=NSMakeRect(cg.origin.x,mainHeight-cg.origin.y-cg.size.height,cg.size.width,cg.size.height);
        [rects addObject:[NSValue valueWithRect:rect]];
    }
    return rects;
}
- (NSRect)clampFrame:(NSRect)frame toScreen:(NSScreen *)screen {
    NSRect visible=screen.visibleFrame;
    CGFloat maxX=MAX(NSMinX(visible),NSMaxX(visible)-frame.size.width);
    CGFloat maxY=MAX(NSMinY(visible),NSMaxY(visible)-frame.size.height);
    frame.origin.x=MIN(MAX(frame.origin.x,NSMinX(visible)),maxX);
    frame.origin.y=MIN(MAX(frame.origin.y,NSMinY(visible)),maxY);
    return frame;
}
- (NSScreen *)screenForFrame:(NSRect)frame fallback:(NSScreen *)fallback {
    NSScreen *best=nil; CGFloat bestArea=0;
    for(NSScreen *screen in NSScreen.screens){
        NSRect inter=NSIntersectionRect(screen.frame,frame);
        CGFloat area=inter.size.width*inter.size.height;
        if(area>bestArea){ bestArea=area; best=screen; }
    }
    return best ?: fallback ?: NSScreen.mainScreen;
}
- (BOOL)frameIsFree:(NSRect)frame obstacles:(NSArray<NSValue *> *)obstacles {
    for(NSValue *value in obstacles)
        if(CGRectIntersectsRect(NSInsetRect(value.rectValue,-kWidgetGap,-kWidgetGap),frame)) return NO;
    return YES;
}
- (NSRect)freeFrameNear:(NSRect)frame screen:(NSScreen *)screen obstacles:(NSArray<NSValue *> *)obstacles {
    frame=[self clampFrame:frame toScreen:screen];
    if([self frameIsFree:frame obstacles:obstacles]) return frame;
    NSRect visible=screen.visibleFrame, best=frame;
    double bestDistance=DBL_MAX; BOOL found=NO;
    const CGFloat step=12;
    for(CGFloat y=NSMinY(visible);y<=NSMaxY(visible)-frame.size.height;y+=step){
        for(CGFloat x=NSMinX(visible);x<=NSMaxX(visible)-frame.size.width;x+=step){
            NSRect candidate=NSMakeRect(x,y,frame.size.width,frame.size.height);
            if(![self frameIsFree:candidate obstacles:obstacles]) continue;
            double dx=candidate.origin.x-frame.origin.x,dy=candidate.origin.y-frame.origin.y;
            double distance=dx*dx+dy*dy;
            if(distance<bestDistance){ bestDistance=distance; best=candidate; found=YES; }
        }
    }
    return found?best:frame;
}
- (void)beginEditing {
    if(editing) return;
    editing=YES;
    NSArray<NSValue *> *obstacles=[self widgetObstacles];
    NSScreen *screen=[self screenForFrame:self.window.frame fallback:self.window.screen];
    NSRect frame=[self freeFrameNear:self.window.frame screen:screen obstacles:obstacles];
    if(!NSEqualRects(frame,self.window.frame)) [self.window setFrame:frame display:YES];
    [self.window saveFrameUsingName:@"Position"];
    __weak Panel *weakSelf=self;
    keyMonitor=[NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown handler:^NSEvent *(NSEvent *event){
        if(event.keyCode==53){
            dispatch_async(dispatch_get_main_queue(),^{ [weakSelf endEditing]; });
            return nil;
        }
        return event;
    }];
    [self.window invalidateCursorRectsForView:self];
    self.needsDisplay=YES;
}
- (void)endEditing {
    if(!editing) return;
    editing=NO;
    if(keyMonitor){ [NSEvent removeMonitor:keyMonitor]; keyMonitor=nil; }
    [self.window saveFrameUsingName:@"Position"];
    [self.window invalidateCursorRectsForView:self];
    self.needsDisplay=YES;
}
- (void)toggleEdit:(id)sender {
    if(editing) [self endEditing]; else [self beginEditing];
}
- (void)setLanguage:(NSMenuItem *)sender {
    [[NSUserDefaults standardUserDefaults] setObject:sender.representedObject forKey:MPLanguageKey];
    if(sharedManager) [sharedManager applyLanguage];
    self.needsDisplay=YES;
}
- (void)mouseDown:(NSEvent *)event {
    if(!editing) return;
    NSPoint startMouse=[NSEvent mouseLocation];
    NSRect startFrame=self.window.frame;
    NSArray<NSValue *> *obstacles=[self widgetObstacles];
    [NSCursor.closedHandCursor set];
    while(YES){
        NSEvent *next=[self.window nextEventMatchingMask:NSEventMaskLeftMouseDragged|NSEventMaskLeftMouseUp untilDate:[NSDate distantFuture] inMode:NSEventTrackingRunLoopMode dequeue:YES];
        if(!next) continue;
        if(next.type==NSEventTypeLeftMouseUp) break;
        NSPoint mouse=[NSEvent mouseLocation];
        NSRect proposed=startFrame;
        proposed.origin.x+=mouse.x-startMouse.x;
        proposed.origin.y+=mouse.y-startMouse.y;
        NSScreen *screen=[self screenForFrame:proposed fallback:self.window.screen];
        proposed=[self clampFrame:proposed toScreen:screen];
        NSRect current=self.window.frame, accepted=current;
        if([self frameIsFree:proposed obstacles:obstacles]){
            accepted=proposed;
        } else {
            NSRect xOnly=NSMakeRect(proposed.origin.x,current.origin.y,proposed.size.width,proposed.size.height);
            NSRect yOnly=NSMakeRect(current.origin.x,proposed.origin.y,proposed.size.width,proposed.size.height);
            if([self frameIsFree:xOnly obstacles:obstacles]) accepted=xOnly;
            else if([self frameIsFree:yOnly obstacles:obstacles]) accepted=yOnly;
        }
        if(!NSEqualRects(accepted,current)) [self.window setFrame:accepted display:YES];
    }
    [NSCursor.openHandCursor set];
    [self.window saveFrameUsingName:@"Position"];
}
- (void)rightMouseDown:(NSEvent *)event {
    NSMenu *menu=[NSMenu new];
    Manager *manager=taskManager();
    [menu addItemWithTitle:MPL(@"menuTaskManager") action:@selector(show:) keyEquivalent:@""].target=manager;
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *edit=[menu addItemWithTitle:editing?MPL(@"menuDone"):MPL(@"menuEdit") action:@selector(toggleEdit:) keyEquivalent:@""];
    edit.target=self;
    NSMenuItem *lang=[menu addItemWithTitle:MPL(@"menuLanguage") action:nil keyEquivalent:@""];
    NSMenu *langMenu=[NSMenu new];
    NSArray *languages=@[@[@"en",@"English"],@[@"tr",@"Türkçe"]];
    for(NSArray *pair in languages){
        NSMenuItem *item=[langMenu addItemWithTitle:pair[1] action:@selector(setLanguage:) keyEquivalent:@""];
        item.target=self; item.representedObject=pair[0];
        item.state=[MPLanguage() isEqualToString:pair[0]]?NSControlStateValueOn:NSControlStateValueOff;
    }
    lang.submenu=langMenu;
    [menu addItem:NSMenuItem.separatorItem];
    [menu addItemWithTitle:MPL(@"menuQuit") action:@selector(terminate:) keyEquivalent:@""].target=NSApp;
    [NSMenu popUpContextMenu:menu withEvent:event forView:self];
}
static void box(NSRect rect, CGFloat radius, NSColor *color){
    [color setFill];
    [[NSBezierPath bezierPathWithRoundedRect:rect xRadius:radius yRadius:radius] fill];
}
- (void)drawRect:(NSRect)rect {
    NSRectFillUsingOperation(self.bounds,NSCompositingOperationClear);
    box(self.bounds,23,[NSColor colorWithWhite:.085 alpha:.87]);
    [[NSColor colorWithWhite:1 alpha:.17] setStroke];
    [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,.5,.5) xRadius:22.5 yRadius:22.5] stroke];
    NSArray *labels=@[@"CPU",@"RAM",MPL(@"storage")];
    NSArray *colors=@[NSColor.systemTealColor,NSColor.systemMintColor,NSColor.systemOrangeColor];
    BOOL turkish=[MPLanguage() isEqualToString:@"tr"];
    NSDictionary *title=@{NSFontAttributeName:[NSFont systemFontOfSize:14 weight:NSFontWeightSemibold],NSForegroundColorAttributeName:NSColor.whiteColor};
    NSDictionary *number=@{NSFontAttributeName:[NSFont monospacedDigitSystemFontOfSize:13 weight:NSFontWeightMedium],NSForegroundColorAttributeName:[NSColor colorWithWhite:1 alpha:.87]};
    for(int i=0;i<3;i++){
        CGFloat y=114-44*i;
        double v=values[i],gb=i==1?memory/1073741824.:capacity/1e9;
        NSString *s=v<0?@"—":i==0?[NSString stringWithFormat:@"%%%.0f",100*v]:[NSString stringWithFormat:@"%.1f / %.0f GB",gb*v,gb];
        if(turkish) s=[s stringByReplacingOccurrencesOfString:@"." withString:@","];
        [labels[i] drawAtPoint:NSMakePoint(20,y+8) withAttributes:title];
        [s drawAtPoint:NSMakePoint(318-[s sizeWithAttributes:number].width,y+8) withAttributes:number];
        box(NSMakeRect(20,y,298,5),2.5,[NSColor colorWithWhite:1 alpha:.16]);
        if(v>0) box(NSMakeRect(20,y,round(298*v),5),2.5,colors[i]);
    }
    if(editing){
        NSBezierPath *outline=[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds,1.5,1.5) xRadius:21.5 yRadius:21.5];
        outline.lineWidth=2; CGFloat dash[2]={6,4};
        [outline setLineDash:dash count:2 phase:0];
        [NSColor.controlAccentColor setStroke];
        [outline stroke];
        NSString *hint=MPL(@"editHint");
        NSDictionary *attrs=@{NSFontAttributeName:[NSFont systemFontOfSize:9.5 weight:NSFontWeightMedium],NSForegroundColorAttributeName:NSColor.whiteColor};
        NSSize size=[hint sizeWithAttributes:attrs];
        NSRect pill=NSMakeRect(round((self.bounds.size.width-size.width-16)/2),4,size.width+16,18);
        box(pill,9,[NSColor colorWithWhite:0 alpha:.62]);
        [hint drawAtPoint:NSMakePoint(round(NSMidX(pill)-size.width/2),round(NSMidY(pill)-size.height/2)) withAttributes:attrs];
    }
}
@end
int main(void){
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        NSRect screen=NSScreen.mainScreen.visibleFrame;
        NSWindow *w=[[NSWindow alloc] initWithContentRect:NSMakeRect(screen.origin.x+220,NSMaxY(screen)-380,338,158) styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
        w.title=@"MasaPanel";
        w.opaque=NO; w.backgroundColor=NSColor.clearColor; w.hasShadow=NO;
        w.level=CGWindowLevelForKey(kCGDesktopIconWindowLevelKey)+1;
        w.collectionBehavior=NSWindowCollectionBehaviorCanJoinAllSpaces|NSWindowCollectionBehaviorStationary|NSWindowCollectionBehaviorIgnoresCycle;
        [w setFrameUsingName:@"Position"];
        w.contentView=[[Panel alloc] initWithFrame:NSMakeRect(0,0,338,158)];
        [w orderFrontRegardless];
        [NSApp run];
        [w orderOut:nil];
    }
    return 0;
}
