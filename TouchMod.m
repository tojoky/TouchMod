// TouchMod.dylib — "new touch" de HotHot porté sur MapTravel (subwaysurfers 1.109, il2cpp v24)
// Principe : on remplace InputManager.FixedUpdate (pointeur dans les MethodInfo, zone __DATA,
// donc aucun patch de code => marche en sideload sans JIT) par une fonction qui :
//   1) laisse le HandleControls d'origine tourner (tap, début/fin de swipe),
//   2) tant que le doigt reste posé, déclenche un swipe à chaque changement de direction
//      (même logique que HandleNewTouch : tolérance 15 px, pas de répétition de la même direction).
#include <mach-o/dyld.h>
#include <mach-o/getsect.h>
#include <mach-o/loader.h>
#include <stdint.h>
#include <stddef.h>
#include <string.h>

// RVA (MapTravel_by_SG / subwaysurfers) — issus d'Il2CppDumper
#define RVA_FIXEDUPDATE   0x17A4074
#define RVA_CONVERT       0x17A4ABC   // ConvertSwipeToInputEventAndRaise(this, Swipe, SwipeDir)
#define RVA_MOUSE         0x1F95710   // Input.GetMouseButton
#define RVA_MOUSE_DOWN    0x1F9577C
#define RVA_MOUSE_UP      0x1F957E8
#define RVA_MOUSE_POS     0x1F95854
#define RVA_TIME          0x1FB1D50

// offsets des champs (identiques à HotHot)
#define OFF_CURSWIPE 0x48
#define OFF_SW_END   0x1C
#define OFF_SW_ENDT  0x2C

enum { UP = 0, DOWN = 1, LEFT = 2, RIGHT = 3, NONE = 4 };
typedef struct { float x, y, z; } V3;

static uintptr_t base;
static void (*orig_FixedUpdate)(void *, const void *);
static void (*Convert)(void *, void *, int, const void *);
static _Bool (*MouseHeld)(void *, int, const void *);
static _Bool (*MouseDown)(void *, int, const void *);
static _Bool (*MouseUp)(void *, int, const void *);
static V3    (*MousePos)(void *, const void *);
static float (*GetTime)(void *, const void *);

static int  lastDir = NONE, triggered = 0;
static float lastX, lastY;

static int swipeDir(float dx, float dy) {          // = GetSwipeDirection de HotHot
    float ax = dx < 0 ? -dx : dx, ay = dy < 0 ? -dy : dy;
    if (ax > ay + 15.f) return dx > 0 ? RIGHT : LEFT;
    if (ay > ax + 15.f) return dy <= 0 ? DOWN : UP;
    return NONE;
}

static void my_FixedUpdate(void *self, const void *mi) {
    uint8_t *o = (uint8_t *)self;
    _Bool down = MouseDown(NULL, 0, NULL);
    if (MouseUp(NULL, 0, NULL) && triggered)
        *(void **)(o + OFF_CURSWIPE) = NULL;       // évite un swipe/tap parasite au relâchement
    orig_FixedUpdate(self, mi);

    if (down) { V3 p = MousePos(NULL, NULL); lastX = p.x; lastY = p.y; lastDir = NONE; triggered = 0; return; }
    if (!MouseHeld(NULL, 0, NULL)) { lastDir = NONE; triggered = 0; return; }

    void *sw = *(void **)(o + OFF_CURSWIPE);
    if (!sw) return;
    V3 p = MousePos(NULL, NULL);
    int d = swipeDir(p.x - lastX, p.y - lastY);
    lastX = p.x; lastY = p.y;
    if (d == NONE || d == lastDir) return;
    float *end = (float *)((uint8_t *)sw + OFF_SW_END);
    end[0] = p.x; end[1] = p.y; end[2] = 0;
    *(float *)((uint8_t *)sw + OFF_SW_ENDT) = GetTime(NULL, NULL);
    Convert(self, sw, d, NULL);
    lastDir = d; triggered = 1;
}

__attribute__((constructor)) static void init(void) {
    base = (uintptr_t)_dyld_get_image_header(0);   // exécutable principal
    orig_FixedUpdate = (void *)(base + RVA_FIXEDUPDATE);
    Convert   = (void *)(base + RVA_CONVERT);
    MouseHeld = (void *)(base + RVA_MOUSE);
    MouseDown = (void *)(base + RVA_MOUSE_DOWN);
    MouseUp   = (void *)(base + RVA_MOUSE_UP);
    MousePos  = (void *)(base + RVA_MOUSE_POS);
    GetTime   = (void *)(base + RVA_TIME);

    // remplace tous les pointeurs vers FixedUpdate dans __DATA (MethodInfo.methodPointer)
    unsigned long size = 0;
    uintptr_t slide = (uintptr_t)_dyld_get_image_vmaddr_slide(0);
    const char *segs[] = { "__DATA", "__DATA_CONST" };
    for (int s = 0; s < 2; s++) {
        uint8_t *start = getsegmentdata((const struct mach_header_64 *)base, segs[s], &size);
        (void)slide;
        if (!start) continue;
        for (uintptr_t *p = (uintptr_t *)start; p < (uintptr_t *)(start + size); p++)
            if (*p == (uintptr_t)orig_FixedUpdate) *p = (uintptr_t)my_FixedUpdate;
    }
}
