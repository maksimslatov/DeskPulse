#import <Cocoa/Cocoa.h>
#import "manager.h"

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];

        Manager *m = [Manager new];
        [m update:nil];
        [NSThread sleepForTimeInterval:1];
        [m update:nil];

        NSUInteger total = m.rows.count;
        assert(total > 0);

        BOOL sawSmallApp = NO, sawProtected = NO, sawRisky = NO;
        double previous = DBL_MAX;
        for (Usage *u in m.rows) {
            if (u.ram > previous) {
                NSLog(@"RAM order failed at %@", u.name);
                abort();
            }
            previous = u.ram;
            if (u.app && u.ram < 150000000) sawSmallApp = YES;
            if (u.locked) sawProtected = YES;
            if (u.risky) {
                sawRisky = YES;
                assert(!u.locked);
                assert([u.path hasPrefix:@"/System/"] ||
                       [u.app.bundleIdentifier hasPrefix:@"com.apple."]);
            }
        }
        if (!sawSmallApp) NSLog(@"warning: no sub-150 MB app in sample");

        [m sort:m.cpu];
        assert(m.rows.count == total);

        m.tabs.selectedSegment = 1;
        [m change:m.tabs];
        assert(m.rows.count == total);

        NSUInteger enabled = 0, disabled = 0;
        for (NSView *v in m.canvas.subviews) {
            if (![v isKindOfClass:NSButton.class]) continue;
            NSButton *b = (NSButton *)v;
            Usage *u = m.rows[b.tag];
            if (u.locked) {
                assert(!b.enabled);
                assert(b.tag < (NSInteger)m.rows.count);
                disabled++;
            } else {
                assert(b.enabled);
                enabled++;
                if (enabled == 1) {
                    b.state = NSControlStateValueOn;
                    [m check:b];
                }
            }
        }
        assert(enabled + disabled == total);
        assert(m.selected.count == (enabled > 0 ? 1 : 0));

        [m sort:m.ram];
        NSLog(@"OK total=%lu enabled=%lu protected=%lu smallApp=%d protectedSeen=%d riskySeen=%d selected=%lu",
              total, enabled, disabled, sawSmallApp, sawProtected, sawRisky, m.selected.count);
    }
    return 0;
}
