// TouchMod.m — dylib injectable (iOS, arm64)
// Hook de UIWindow -sendEvent: : affiche un point sous chaque doigt
// et fournit un point d'accroche pour modifier le comportement tactile.

#import <UIKit/UIKit.h>
#import <objc/runtime.h>

// ---- Réglages ----
static const CGFloat kDotSize   = 44.0;
static const CGFloat kDotAlpha  = 0.45;
static BOOL gShowDots = YES;

static void (*orig_sendEvent)(UIWindow *, SEL, UIEvent *);
static NSMapTable<UITouch *, UIView *> *gDots;

// ---- Point d'accroche : modifie ici ton « touch mod » ----
// Appelé pour chaque touche (début / déplacement / fin).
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
            if (gShowDots) updateDot(t, self);
        }
    }
    orig_sendEvent(self, _cmd, event);
}

__attribute__((constructor))
static void TouchModInit(void) {
    gDots = [NSMapTable weakToStrongObjectsMapTable];
    Method m = class_getInstanceMethod([UIWindow class], @selector(sendEvent:));
    orig_sendEvent = (void *)method_getImplementation(m);
    method_setImplementation(m, (IMP)new_sendEvent);
    NSLog(@"[TouchMod] chargé");
}
