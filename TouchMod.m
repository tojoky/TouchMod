// TouchMod.m — dylib injectable (iOS, arm64)
// But : swipes continus SANS retirer le doigt.
// Dès que le doigt a parcouru kSwipeThreshold points depuis son point d'ancrage,
// le mod simule « fin de touche » puis « début de touche » sur la vue du jeu
// (Unity), ce qui remet le détecteur de swipe du jeu à zéro. On peut donc
// enchaîner gauche / droite / haut / bas en gardant le doigt posé.
// Toujours actif dès le lancement. Bannière « TouchMod actif » 3 s au démarrage.

#import <UIKit/UIKit.h>
#import <objc/runtime.h>

// Méthode privée d'UITouch (même technique que les outils de tests tactiles)
@interface UITouch (TouchModPrivate)
- (void)setPhase:(UITouchPhase)phase;
@end

// ---- Réglages ----
static const CGFloat        kSwipeThreshold = 40.0;   // distance (pt) avant un nouveau swipe
static const NSTimeInterval kRebeginDelay   = 0.02;   // pause entre fin et début de touche
static const NSTimeInterval kCooldown       = 0.04;   // anti-double déclenchement
static const BOOL           kShowDots       = YES;    // YES = point sous chaque doigt
static const BOOL           kDebug          = YES;    // YES = petit texte de diagnostic en bas à gauche

static void (*orig_sendEvent)(UIWindow *, SEL, UIEvent *);
static NSMapTable<UITouch *, NSValue *> *gAnchor;     // point d'ancrage par doigt
static NSMapTable<UITouch *, UIView *>  *gDots;
static NSTimeInterval gLastTrigger = 0;

static BOOL isGameView(UIView *v) {
    // Tout sauf les contrôles / listes UIKit (boutons, scroll...). Le jeu Unity est le reste.
    if (!v) return NO;
    for (UIView *x = v; x; x = x.superview)
        if ([x isKindOfClass:[UIControl class]] || [x isKindOfClass:[UIScrollView class]]) return NO;
    return YES;
}

static UILabel *gHUD;
static NSUInteger gCount = 0;
static void hud(UIWindow *w, NSString *cls) {
    if (!kDebug) return;
    if (!gHUD) {
        gHUD = [[UILabel alloc] init];
        gHUD.numberOfLines = 2;
        gHUD.font = [UIFont boldSystemFontOfSize:12];
        gHUD.textColor = UIColor.greenColor;
        gHUD.backgroundColor = [UIColor colorWithWhite:0 alpha:0.6];
        gHUD.userInteractionEnabled = NO;
    }
    if (gHUD.superview != w) [w addSubview:gHUD];
    gHUD.frame = CGRectMake(8, w.bounds.size.height - w.safeAreaInsets.bottom - 48, 300, 40);
    gHUD.text = [NSString stringWithFormat:@"TouchMod debug\nvue: %@ | relances: %lu", cls, (unsigned long)gCount];
    [w bringSubviewToFront:gHUD];
}

static void drawDot(UITouch *t, UIWindow *w) {
    UIView *dot = [gDots objectForKey:t];
    if (t.phase == UITouchPhaseEnded || t.phase == UITouchPhaseCancelled) {
        [dot removeFromSuperview]; [gDots removeObjectForKey:t]; return;
    }
    if (!dot) {
        dot = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 44, 44)];
        dot.userInteractionEnabled = NO;
        dot.backgroundColor = [UIColor colorWithWhite:1 alpha:0.45];
        dot.layer.cornerRadius = 22;
        [gDots setObject:dot forKey:t];
        [w addSubview:dot];
    }
    dot.center = [t locationInView:w];
    [w bringSubviewToFront:dot];
}

// Relance le « toucher » : fin immédiate puis début au même endroit.
// On force aussi la phase de l'UITouch, car Unity lit touch.phase.
static void rebegin(UITouch *t, UIView *v, UIEvent *event) {
    NSSet *set = [NSSet setWithObject:t];
    [t setPhase:UITouchPhaseEnded];
    [v touchesEnded:set withEvent:event];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kRebeginDelay * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        if (![gAnchor objectForKey:t]) return;   // doigt réellement levé entre-temps
        [t setPhase:UITouchPhaseBegan];
        [v touchesBegan:set withEvent:event];
        [t setPhase:UITouchPhaseMoved];
    });
}

static void processTouches(UIWindow *w, UIEvent *event) {
    for (UITouch *t in event.allTouches) {
        if (kShowDots) drawDot(t, w);

        UIView *v = t.view;
        hud(w, v ? NSStringFromClass([v class]) : @"nil");
        if (!isGameView(v)) continue;
        CGPoint p = [t locationInView:nil];

        switch (t.phase) {
            case UITouchPhaseBegan:
                [gAnchor setObject:[NSValue valueWithCGPoint:p] forKey:t];
                break;
            case UITouchPhaseMoved: {
                NSValue *a = [gAnchor objectForKey:t];
                if (!a) { [gAnchor setObject:[NSValue valueWithCGPoint:p] forKey:t]; break; }
                CGPoint s = a.CGPointValue;
                CGFloat dx = p.x - s.x, dy = p.y - s.y;
                NSTimeInterval now = [NSProcessInfo processInfo].systemUptime;
                if (MAX(fabs(dx), fabs(dy)) >= kSwipeThreshold && now - gLastTrigger > kCooldown) {
                    gLastTrigger = now;
                    gCount++;
                    [gAnchor setObject:[NSValue valueWithCGPoint:p] forKey:t];
                    rebegin(t, v, event);
                }
                break;
            }
            case UITouchPhaseEnded:
            case UITouchPhaseCancelled:
                [gAnchor removeObjectForKey:t];
                break;
            default: break;
        }
    }
}

static void new_sendEvent(UIWindow *self, SEL _cmd, UIEvent *event) {
    orig_sendEvent(self, _cmd, event);          // le jeu traite d'abord le mouvement
    if (event.type == UIEventTypeTouches) processTouches(self, event);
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
    gAnchor = [NSMapTable weakToStrongObjectsMapTable];
    gDots   = [NSMapTable weakToStrongObjectsMapTable];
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
    NSLog(@"[TouchMod] chargé et actif (swipes continus)");
}
