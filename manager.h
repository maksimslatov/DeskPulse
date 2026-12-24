#import <Cocoa/Cocoa.h>
#import <libproc.h>
#import <mach/mach_time.h>
#import <signal.h>
#import <unistd.h>
#import "Localization.h"

@interface ListCanvas : NSView
@end
@implementation ListCanvas
- (BOOL)isFlipped { return YES; }
@end

@interface Usage : NSObject
@property(strong) NSRunningApplication *app;
@property double ram,cpu;
@property(copy) NSString *name,*key,*path;
@property int pid;
@property BOOL locked,rss,risky;
@end
@implementation Usage
@end

@interface Manager : NSObject <NSWindowDelegate>
@property(strong) NSWindow *window;
@property(strong) NSSegmentedControl *tabs;
@property(strong) NSButton *ram,*cpu,*closeButton;
@property(strong) NSTextField *status;
@property(strong) ListCanvas *canvas;
@property(strong) NSMutableSet *selected;
@property(strong) NSDictionary *last;
@property(strong) NSArray<Usage *> *rows;
@property(strong) NSTimer *timer;
@property BOOL byCPU;
@property(strong) NSArray<Usage *> *all;
@property double stamp;
@end

@implementation Manager
static NSTextField *label(NSView *parent,NSString *s,CGFloat x,CGFloat y,CGFloat width){
    NSTextField *f=[NSTextField labelWithString:s];
    f.frame=NSMakeRect(x,y,width,19);
    f.lineBreakMode=NSLineBreakByTruncatingTail;
    [parent addSubview:f];
    return f;
}
- (NSButton *)heading:(CGFloat)x {
    NSButton *b=[NSButton buttonWithTitle:@"" target:self action:@selector(sort:)];
    b.bordered=NO; b.alignment=NSTextAlignmentRight;
    b.frame=NSMakeRect(x,431,102,24);
    [self.window.contentView addSubview:b];
    return b;
}
- (instancetype)init {
    if(!(self=[super init])) return nil;
    _window=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,500,510) styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable backing:NSBackingStoreBuffered defer:NO];
    _window.title=MPL(@"windowTitle");
    _window.releasedWhenClosed=NO; _window.delegate=self;
    [_window center];
    NSView *v=_window.contentView;
    _tabs=[NSSegmentedControl segmentedControlWithLabels:@[MPL(@"tabProcesses"),MPL(@"tabQuit")] trackingMode:NSSegmentSwitchTrackingSelectOne target:self action:@selector(change:)];
    _tabs.frame=NSMakeRect(90,467,320,28); _tabs.selectedSegment=0;
    [v addSubview:_tabs];
    _ram=[self heading:265]; _cpu=[self heading:370];
    NSScrollView *scroll=[[NSScrollView alloc] initWithFrame:NSMakeRect(0,49,500,376)];
    scroll.hasVerticalScroller=YES; scroll.drawsBackground=NO;
    _canvas=[[ListCanvas alloc] initWithFrame:NSMakeRect(0,0,480,376)];
    scroll.documentView=_canvas; [v addSubview:scroll];
    _status=label(v,@"",20,14,287); _status.textColor=NSColor.secondaryLabelColor;
    _closeButton=[NSButton buttonWithTitle:MPL(@"quitSelected") target:self action:@selector(quitSelected:)];
    _closeButton.frame=NSMakeRect(306,9,180,32);
    [v addSubview:_closeButton];
    _selected=[NSMutableSet set];
    return self;
}
- (void)applyLanguage {
    self.window.title=MPL(@"windowTitle");
    [self.tabs setLabel:MPL(@"tabProcesses") forSegment:0];
    [self.tabs setLabel:MPL(@"tabQuit") forSegment:1];
    self.closeButton.title=MPL(@"quitSelected");
    [self render];
}
- (void)show:(id)sender {
    if(!self.timer){
        self.tabs.selectedSegment=0;
        [self update:nil];
        self.timer=[NSTimer scheduledTimerWithTimeInterval:2 target:self selector:@selector(update:) userInfo:nil repeats:YES];
        self.timer.tolerance=.25;
    }
    [NSApp activateIgnoringOtherApps:YES];
    [self.window makeKeyAndOrderFront:nil];
}
- (void)windowWillClose:(NSNotification *)note {
    [self.timer invalidate]; self.timer=nil;
    self.all=nil; self.rows=nil; self.last=nil; self.canvas.subviews=@[];
    [self.selected removeAllObjects];
}
- (void)change:(id)sender {
    [self.selected removeAllObjects];
    [self render];
}
- (void)sort:(id)sender {
    self.byCPU=sender==self.cpu;
    [self render];
}
- (void)footer {
    NSUInteger count=self.selected.count;
    self.closeButton.hidden=self.tabs.selectedSegment!=1;
    self.closeButton.enabled=count>0;
    self.status.stringValue=count?[NSString stringWithFormat:MPL(@"selectedCount"),count]:[NSString stringWithFormat:MPL(@"processCount"),self.rows.count];
}
- (void)check:(NSButton *)b {
    Usage *u=self.rows[b.tag];
    if(b.state && !u.locked) [self.selected addObject:u.key];
    else [self.selected removeObject:u.key];
    [self footer];
}
static NSString *identity(int pid,struct rusage_info_v2 r){
    return [NSString stringWithFormat:@"%d-%llu",pid,r.ri_proc_start_abstime];
}
static NSString *executable(int pid){
    char path[PROC_PIDPATHINFO_MAXSIZE]={};
    return proc_pidpath(pid,path,sizeof path)>0 ? @(path) : @"";
}
static BOOL permitted(int pid,NSString *path){
    struct proc_bsdinfo b={};
    if(pid<=1 || pid==getpid() || proc_pidinfo(pid,PROC_PIDTBSDINFO,0,&b,sizeof b)!=sizeof b || b.pbi_uid!=getuid()) return NO;
    if([path hasPrefix:@"/System/Applications/"]) return YES;
    return [path hasPrefix:@"/Applications/"] || [path hasPrefix:[NSHomeDirectory() stringByAppendingString:@"/"]];
}
static BOOL isRisky(Usage *u){
    if(u.locked) return NO;
    NSString *bundle=u.app.bundleIdentifier;
    return [u.path hasPrefix:@"/System/"] || [bundle hasPrefix:@"com.apple."];
}
- (void)quitSelected:(id)sender {
    if(self.tabs.selectedSegment!=1 || !self.selected.count) return;
    NSArray *snapshot=self.rows;
    NSMutableArray *riskyNames=[NSMutableArray array];
    for(Usage *u in snapshot) if([self.selected containsObject:u.key] && u.risky)
        [riskyNames addObject:[NSString stringWithFormat:@"%@ (%d)",u.name,u.pid]];
    if(riskyNames.count){
        NSAlert *alert=[NSAlert new];
        alert.messageText=MPL(@"confirmTitle");
        alert.informativeText=[NSString stringWithFormat:MPL(@"confirmBody"),[riskyNames componentsJoinedByString:@", "]];
        [alert addButtonWithTitle:MPL(@"cancel")];
        [alert addButtonWithTitle:MPL(@"quit")];
        if([alert runModal]!=NSAlertSecondButtonReturn) return;
    }
    NSUInteger failed=0,sent=0;
    for(Usage *u in snapshot){
        if(u.locked || ![self.selected containsObject:u.key]) continue;
        struct rusage_info_v2 r={};
        if(!permitted(u.pid,u.path) || ![executable(u.pid) isEqual:u.path] ||
           proc_pid_rusage(u.pid,RUSAGE_INFO_V2,(rusage_info_t*)&r) ||
           ![identity(u.pid,r) isEqual:u.key]){failed++;continue;}
        BOOL ok=u.app && u.app.activationPolicy==NSApplicationActivationPolicyRegular ?
            [u.app terminate] : (kill(u.pid,SIGTERM)==0);
        if(ok){ sent++; [self.selected removeObject:u.key]; } else failed++;
    }
    [self render];
    self.status.stringValue=[NSString stringWithFormat:MPL(@"result"),sent,failed];
}
- (void)update:(id)sender {
    double now=NSProcessInfo.processInfo.systemUptime;
    mach_timebase_info_data_t scale;
    mach_timebase_info(&scale);
    double activeCPU=NSProcessInfo.processInfo.activeProcessorCount;
    double elapsed=(now-self.stamp)*1e9*activeCPU;
    int selfPid=getpid();
    NSMutableDictionary<NSNumber *,NSRunningApplication *> *apps=[NSMutableDictionary dictionary];
    for(NSRunningApplication *a in NSWorkspace.sharedWorkspace.runningApplications){
        if(a.terminated) continue;
        pid_t pid=a.processIdentifier;
        if(pid<=0 || pid==selfPid) continue;
        apps[@(pid)]=a;
    }
    NSMutableDictionary<NSNumber *,NSArray *> *psInfo=[NSMutableDictionary dictionary];
    FILE *f=popen("/bin/ps -axo pid=,rss=,pcpu=,ucomm=","r");
    if(f){
        char line[2048],name[1024]; int pid; unsigned long long kb; double cpu;
        while(fgets(line,sizeof line,f)){
            if(sscanf(line,"%d %llu %lf %1023[^\n]",&pid,&kb,&cpu,name)!=4) continue;
            NSString *procName=[@(name) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            psInfo[@(pid)]=@[@(kb*1024),@(cpu/activeCPU),procName];
        }
        pclose(f);
    }
    NSMutableDictionary *next=[NSMutableDictionary dictionary];
    NSMutableDictionary<NSNumber *,Usage *> *byPid=[NSMutableDictionary dictionary];
    NSMutableSet *readable=[NSMutableSet set];
    int size=proc_listallpids(NULL,0)+512;
    NSMutableData *data=[NSMutableData dataWithLength:size*sizeof(int)];
    int *pids=data.mutableBytes;
    int n=proc_listallpids(pids,(int)data.length);
    for(int i=0;i<n && i<size;i++){
        int pid=pids[i];
        struct rusage_info_v2 r={};
        if(proc_pid_rusage(pid,RUSAGE_INFO_V2,(rusage_info_t*)&r)) continue;
        [readable addObject:@(pid)];
        NSString *key=identity(pid,r);
        uint64_t ticks=r.ri_user_time+r.ri_system_time;
        if(pid!=selfPid) next[key]=@(ticks);
        if(pid==selfPid) continue;
        BOOL backgroundApp=apps[@(pid)]!=nil;
        if(!backgroundApp && r.ri_phys_footprint<150000000) continue;
        Usage *u=[Usage new]; u.pid=pid; u.key=key; u.ram=r.ri_phys_footprint;
        NSNumber *old=self.last[key];
        u.cpu=old && elapsed>0 && ticks>=old.unsignedLongLongValue ?
            (ticks-old.unsignedLongLongValue)*100.0*scale.numer/scale.denom/elapsed : -1;
        u.path=executable(pid);
        u.app=apps[@(pid)] ?: [NSRunningApplication runningApplicationWithProcessIdentifier:pid];
        char name[256]={}; proc_name(pid,name,sizeof name);
        u.name=u.app.localizedName.length?u.app.localizedName:(u.path.length?u.path.lastPathComponent:@(name));
        u.locked=!permitted(pid,u.path);
        u.risky=isRisky(u);
        byPid[@(pid)]=u;
    }
    for(NSNumber *pidKey in psInfo){
        int pid=pidKey.intValue;
        if(pid==selfPid || [readable containsObject:pidKey]) continue;
        NSArray *info=psInfo[pidKey];
        unsigned long long bytes=[info[0] unsignedLongLongValue];
        if(!apps[pidKey] && bytes<150000000) continue;
        Usage *u=[Usage new]; u.pid=pid; u.key=pidKey.stringValue;
        u.ram=bytes; u.cpu=[info[1] doubleValue];
        u.path=executable(pid);
        u.app=apps[pidKey] ?: [NSRunningApplication runningApplicationWithProcessIdentifier:pid];
        u.name=u.app.localizedName.length?u.app.localizedName:(u.path.length?u.path.lastPathComponent:info[2]);
        u.locked=YES; u.rss=YES;
        byPid[pidKey]=u;
    }
    for(NSNumber *pidKey in apps){
        if(byPid[pidKey]) continue;
        int pid=pidKey.intValue;
        NSArray *info=psInfo[pidKey];
        Usage *u=[Usage new]; u.pid=pid; u.key=pidKey.stringValue;
        u.ram=info?[info[0] unsignedLongLongValue]:0;
        u.cpu=info?[info[1] doubleValue]:-1;
        u.path=executable(pid);
        u.app=apps[pidKey];
        u.name=u.app.localizedName.length?u.app.localizedName:(u.path.length?u.path.lastPathComponent:(info?info[2]:@"—"));
        u.locked=!permitted(pid,u.path); u.rss=YES;
        u.risky=isRisky(u);
        byPid[pidKey]=u;
    }
    self.last=next; self.stamp=now;
    self.all=byPid.allValues;
    [self render];
}
- (void)render {
    BOOL picking=self.tabs.selectedSegment==1;
    self.rows=[self.all sortedArrayUsingComparator:^NSComparisonResult(Usage *a,Usage *b){
        double x=self.byCPU?a.cpu:a.ram,y=self.byCPU?b.cpu:b.ram;
        return x==y?[a.name localizedStandardCompare:b.name]:x>y?NSOrderedAscending:NSOrderedDescending;
    }];
    [self.selected intersectSet:[NSSet setWithArray:[self.rows valueForKey:@"key"]]];
    self.ram.title=self.byCPU?@"RAM":[NSString stringWithFormat:@"%@ ↓",@"RAM"];
    self.cpu.title=self.byCPU?[NSString stringWithFormat:@"%@ ↓",@"CPU"]:@"CPU";
    self.canvas.subviews=@[];
    [self.canvas setFrameSize:NSMakeSize(480,MAX(376,self.rows.count*38))];
    if(!self.rows.count) label(self.canvas,MPL(@"noProcesses"),24,24,410);
    BOOL turkish=[MPLanguage() isEqualToString:@"tr"];
    NSInteger i=0;
    for(Usage *u in self.rows){
        CGFloat y=38*i;
        if(picking){
            NSButton *b=[NSButton checkboxWithTitle:@"" target:self action:@selector(check:)];
            b.tag=i; b.state=[self.selected containsObject:u.key];
            b.frame=NSMakeRect(18,y+8,22,22);
            b.enabled=!u.locked;
            [b setAccessibilityLabel:u.name];
            [self.canvas addSubview:b];
        }
        CGFloat left=picking?48:22;
        NSImageView *icon=[[NSImageView alloc] initWithFrame:NSMakeRect(left,y+7,24,24)];
        icon.image=u.app.icon?:[NSImage imageWithSystemSymbolName:@"gearshape" accessibilityDescription:nil];
        [self.canvas addSubview:icon];
        label(self.canvas,u.name?:@"—",left+32,y+2,230-left).toolTip=u.path;
        NSMutableArray *details=[NSMutableArray arrayWithObject:[NSString stringWithFormat:@"PID %d",u.pid]];
        if(u.rss) [details addObject:@"RSS"];
        if(u.locked) [details addObject:MPL(@"protected")];
        if(u.risky) [details addObject:MPL(@"risky")];
        NSTextField *detail=label(self.canvas,[details componentsJoinedByString:@" · "],left+32,y+20,235-left);
        detail.font=[NSFont systemFontOfSize:10]; detail.textColor=NSColor.secondaryLabelColor;
        NSString *mem=u.ram<0?@"—":[NSString stringWithFormat:@"%.0f MB",u.ram/1000000];
        NSString *cpu=u.cpu<0?@"—":[NSString stringWithFormat:@"%.1f%%",MIN(100,u.cpu)];
        if(turkish) cpu=[cpu stringByReplacingOccurrencesOfString:@"." withString:@","];
        label(self.canvas,mem,265,y+10,102).alignment=NSTextAlignmentRight;
        label(self.canvas,cpu,370,y+10,102).alignment=NSTextAlignmentRight;
        i++;
    }
    [self footer];
}
@end
