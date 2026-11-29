// TouchMod.m — dylib injectable (iOS, arm64)
// Toujours actif dès le lancement de l'app, sans menu ni réglage.
// - Hook de UIWindow -sendEvent: (toutes les fenêtres, y compris Unity)
// - Un point suit chaque doigt
// - Bannière « TouchMod actif » 3 s au lancement pour confirmer l'injection

#import <UIKit/UIKit.h>
#import <objc/runtime.h>

static const CGFloat kDotSize  = 44.0;
static const CGFloat kDotAlpha = 0.45;

static void (*orig_sendEvent)(UIWindow *, SEL, UIEvent *);
static NSMapTable<UITouch *, UIView *> *gDots;

// ---- Point d'accroche : ajoute ici ton « touch mod » ----
static void TouchModHandle(UITouch *t, UIWindow *w) {
    CGPoint p = [t locationInView:w];
    (void)p;
    // Exemple : if (t.phase == UITouchPhaseBegan) { ... }
}

static void updateDot(UITouch *t, UIWindow *w) {
    UIView *dot = [gDots objectForKey:t];
    if (t.phase == UITouchPhaseEnded || t.phase == UITouchPhaseCancelled) {
        [dot removeFromSuperview];
        [gDots removeObjectForKey:t];
        return;
    }
    if (!dot) {
        dot = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kDotSize, kDotSize)];
        dot.userInteractionEnabled = NO;
        dot.backgroundColor = [UIColor colorWithWhite:1 alpha:kDotAlpha];
        dot.layer.cornerRadius = kDotSize / 2;
        dot.layer.borderWidth = 2;
        dot.layer.borderColor = [UIColor colorWithWhite:0 alpha:0.5].CGColor;
        [gDots setObject:dot forKey:t];
        [w addSubview:dot];
    }
    dot.center = [t locationInView:w];
    [w bringSubviewToFront:dot];
}

static void new_sendEvent(UIWindow *self, SEL _cmd, UIEvent *event) {
    if (event.type == UIEventTypeTouches) {
        for (UITouch *t in event.allTouches) {
            TouchModHandle(t, self);
            updateDot(t, self);
        }
    }
    orig_sendEvent(self, _cmd, event);
}

static UIWindow *findKeyWindow(void) {
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
        if (![s isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *x in ((UIWindowScene *)s).windows)
            if (x.isKeyWindow) return x;
    }
    return UIApplication.sharedApplication.windows.firstObject;
}

static void showBanner(void) {
    UIWindow *w = findKeyWindow();
    if (!w) return;
    UILabel *l = [[UILabel alloc] init];
    l.text = @"  TouchMod actif ✅  ";
    l.textColor = UIColor.whiteColor;
    l.backgroundColor = [UIColor colorWithWhite:0 alpha:0.75];
    l.font = [UIFont boldSystemFontOfSize:16];
    l.layer.cornerRadius = 14;
    l.clipsToBounds = YES;
    l.userInteractionEnabled = NO;
    [l sizeToFit];
    CGRect f = l.frame; f.size.height = 32; l.frame = f;
    l.center = CGPointMake(w.bounds.size.width / 2, w.safeAreaInsets.top + 40);
    [w addSubview:l];
    [UIView animateWithDuration:0.5 delay:3.0 options:0
                     animations:^{ l.alpha = 0; }
                     completion:^(BOOL d){ [l removeFromSuperview]; }];
}

__attribute__((constructor))
static void TouchModInit(void) {
    gDots = [NSMapTable weakToStrongObjectsMapTable];
    Method m = class_getInstanceMethod([UIWindow class], @selector(sendEvent:));
    orig_sendEvent = (void *)method_getImplementation(m);
    method_setImplementation(m, (IMP)new_sendEvent);

    __block BOOL shown = NO;
    [[NSNotificationCenter defaultCenter]
        addObserverForName:UIApplicationDidBecomeActiveNotification
                    object:nil queue:NSOperationQueue.mainQueue
                usingBlock:^(NSNotification *n) {
        if (shown) return;
        shown = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ showBanner(); });
    }];
    NSLog(@"[TouchMod] chargé et actif");
}
