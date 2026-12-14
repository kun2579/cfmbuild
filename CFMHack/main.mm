// CFMHack_T —— 只做「点位瞬移」，不画框不瞄准（和你包里自带的功能不冲突）
// 目标: cf.app / UnityFramework (il2cpp)
// 编译: Theos -> make package RECON=0
// 注入: 全能签「添加第三方库」选它，注入路径 @executable，注入目录 Frameworks/

#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <math.h>
#include <vector>

// ================== 参数 ==================
static const float kMaxDist      = 35.0f;   // 单次传送最大距离(米)
static const int   kCooldownMs   = 3000;    // 冷却(毫秒)
static const int   kWriteFrames  = 50;      // 连写帧数(0.8秒)
static const int   kFrameMs      = 16;
static const bool  kAllowOver    = false;   // true = 解除距离限制

// ================== il2cpp ABI ==================
typedef struct { void* klass; void* monitor; } Il2CppObject;
typedef struct { void* klass; void* monitor; void* bounds; uintptr_t max_length; void* vector[1]; } Il2CppArray;
typedef struct Il2CppClass Il2CppClass;
typedef struct Il2CppDomain Il2CppDomain;
typedef struct Il2CppImage Il2CppImage;
typedef struct Il2CppAssembly Il2CppAssembly;
typedef struct Il2CppType Il2CppType;
typedef struct MethodInfo MethodInfo;
struct Vector3 { float x, y, z; };

static Il2CppDomain*   (*p_domain_get)();
static Il2CppAssembly**(*p_domain_asm)(Il2CppDomain*, size_t*);
static Il2CppImage*    (*p_asm_image)(Il2CppAssembly*);
static Il2CppClass*    (*p_class_from_name)(Il2CppImage*, const char*, const char*);
static MethodInfo*     (*p_method)(Il2CppClass*, const char*, int);
static Il2CppType*     (*p_class_type)(Il2CppClass*);
static Il2CppObject*   (*p_type_object)(Il2CppType*);

static std::vector<Il2CppImage*> gImages;

static void InitIl2Cpp(void) {
    p_domain_get    = (decltype(p_domain_get))dlsym(RTLD_DEFAULT, "il2cpp_domain_get");
    p_domain_asm    = (decltype(p_domain_asm))dlsym(RTLD_DEFAULT, "il2cpp_domain_get_assemblies");
    p_asm_image     = (decltype(p_asm_image))dlsym(RTLD_DEFAULT, "il2cpp_assembly_get_image");
    p_class_from_name=(decltype(p_class_from_name))dlsym(RTLD_DEFAULT, "il2cpp_class_from_name");
    p_method        = (decltype(p_method))dlsym(RTLD_DEFAULT, "il2cpp_class_get_method_from_name");
    p_class_type    = (decltype(p_class_type))dlsym(RTLD_DEFAULT, "il2cpp_class_get_type");
    p_type_object   = (decltype(p_type_object))dlsym(RTLD_DEFAULT, "il2cpp_type_get_object");

    if (!p_domain_get || !p_class_from_name) { NSLog(@"[TP] il2cpp 解析失败"); return; }
    Il2CppDomain* d = p_domain_get();
    size_t n = 0;
    Il2CppAssembly** asms = d ? p_domain_asm(d, &n) : nullptr;
    for (size_t i = 0; asms && i < n; i++) {
        Il2CppImage* img = p_asm_image(asms[i]);
        if (img) gImages.push_back(img);
    }
    NSLog(@"[TP] il2cpp 就绪 image=%zu", gImages.size());
}

static Il2CppClass* FindClass(const char* name, const char* ns = "") {
    for (auto* img : gImages) {
        Il2CppClass* k = p_class_from_name(img, ns, name);
        if (k) return k;
    }
    return nullptr;
}
static void* MethodPtr(Il2CppClass* k, const char* name, int argc) {
    if (!k) return nullptr;
    MethodInfo* m = p_method(k, name, argc);
    return m ? *(void**)m : nullptr;
}

// ================== Unity 接口 ==================
static Il2CppClass *kTrans, *kComp, *kObj, *kCam;
static void *pGetTransform, *pGetPos, *pSetPos, *pFind, *pCamMain;

typedef Il2CppObject* (*Fn_Get)(void*);
typedef Vector3       (*Fn_Pos)(void*);
typedef void          (*Fn_SetPos)(void*, Vector3);
typedef Il2CppObject* (*Fn_Static)();
typedef Il2CppArray*  (*Fn_Find)(Il2CppObject*);

static void SetupUnity(void) {
    kTrans = FindClass("Transform", "UnityEngine");
    kComp  = FindClass("Component", "UnityEngine");
    kObj   = FindClass("Object", "UnityEngine");
    kCam   = FindClass("Camera", "UnityEngine");

    if (kComp)  pGetTransform = MethodPtr(kComp, "get_transform", 0);
    if (kTrans) { pGetPos = MethodPtr(kTrans, "get_position", 0); pSetPos = MethodPtr(kTrans, "set_position", 1); }
    if (kObj)   pFind = MethodPtr(kObj, "FindObjectsOfType", 1);
    if (kCam)   pCamMain = MethodPtr(kCam, "get_main", 0);
    NSLog(@"[TP] tr=%p pos=%p setpos=%p find=%p cam=%p", pGetTransform, pGetPos, pSetPos, pFind, pCamMain);
}

static Il2CppObject* GetTransform(void* o) { return (o && pGetTransform) ? ((Fn_Get)pGetTransform)(o) : nullptr; }
static Vector3 GetPos(void* t) { return (t && pGetPos) ? ((Fn_Pos)pGetPos)(t) : Vector3{0,0,0}; }
static void SetPos(void* t, Vector3 v) { if (t && pSetPos) ((Fn_SetPos)pSetPos)(t, v); }
static Il2CppObject* MainCamera(void) { return pCamMain ? ((Fn_Static)pCamMain)() : nullptr; }
static Il2CppArray* FindAll(Il2CppClass* k) {
    if (!k || !pFind || !p_type_object) return nullptr;
    return ((Fn_Find)pFind)(p_type_object(p_class_type(k)));
}

// ================== 实体类 ==================
static const char* kClasses[] = {
    "Player","PVPPlayerPawn","CharacterPawn","ActorPlayer","PlayerPawn",
    "BioGamePlayerHeroPawn","BioBigWorldPlayerHeroPawn","BioBigWorldRebelSoldierPawn",
    "BioBigWorldRebelSoldier2Pawn","BioGameMonkeyKingHeroPawn","BioGameJiXieLieShouHeroPawn",
    nullptr
};
static std::vector<Il2CppClass*> gKlasses;
static Il2CppObject* gLocal = nullptr;

static void ScanLocal(void) {
    Il2CppObject* cam = MainCamera();
    if (!cam) return;
    Vector3 cp = GetPos(GetTransform(cam));
    Il2CppObject* best = nullptr;
    float bd = 4.0f;
    for (auto* k : gKlasses) {
        Il2CppArray* arr = FindAll(k);
        if (!arr) continue;
        uintptr_t n = arr->max_length;
        if (n == 0 || n > 800) continue;
        for (uintptr_t i = 0; i < n; i++) {
            Il2CppObject* o = (Il2CppObject*)arr->vector[i];
            if (!o) continue;
            void* tr = GetTransform(o);
            if (!tr) continue;
            Vector3 p = GetPos(tr);
            float d = sqrtf((p.x-cp.x)*(p.x-cp.x)+(p.y-cp.y)*(p.y-cp.y)+(p.z-cp.z)*(p.z-cp.z));
            if (d < bd) { bd = d; best = o; }
        }
    }
    if (best && best != gLocal) {
        gLocal = best;
        NSLog(@"[TP] 锁定自己 %p 距离 %.2f", gLocal, bd);
    }
}

// ================== 点位 ==================
#define kPts 6
static Vector3 gPts[kPts];
static bool    gSet[kPts] = {false};
static CFAbsoluteTime gLastTp = 0;

static void SavePoint(int i) {
    if (i < 0 || i >= kPts) return;
    if (!gLocal) ScanLocal();
    if (!gLocal) { NSLog(@"[TP] 还没锁定自己"); return; }
    Vector3 p = GetPos(GetTransform(gLocal));
    if (p.x == 0 && p.y == 0 && p.z == 0) { NSLog(@"[TP] 坐标异常"); return; }
    gPts[i] = p; gSet[i] = true;
    NSLog(@"[TP] S%d 记录 %.1f %.1f %.1f", i+1, p.x, p.y, p.z);
}

static void TeleportTo(int i) {
    if (i < 0 || i >= kPts || !gSet[i]) { NSLog(@"[TP] T%d 未记录", i+1); return; }
    if (!gLocal) ScanLocal();
    if (!gLocal) { NSLog(@"[TP] 没有自己"); return; }
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if ((now - gLastTp) * 1000.0 < kCooldownMs) { NSLog(@"[TP] 冷却中"); return; }

    Vector3 cur = GetPos(GetTransform(gLocal));
    Vector3 t = gPts[i];
    float d = sqrtf((t.x-cur.x)*(t.x-cur.x)+(t.y-cur.y)*(t.y-cur.y)+(t.z-cur.z)*(t.z-cur.z));
    if (d > kMaxDist && !kAllowOver) { NSLog(@"[TP] 距离 %.1fm 超限", d); return; }
    gLastTp = now;

    for (int n = 0; n < kWriteFrames; n++) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(n * kFrameMs * NSEC_PER_MSEC)),
                       dispatch_get_main_queue(), ^{
            if (!gLocal) return;
            void* tr = GetTransform(gLocal);
            if (tr) SetPos(tr, t);
        });
    }
    NSLog(@"[TP] T%d 传送 %.1fm", i+1, d);
}

// ================== 面板 ==================
static UIWindow* gWin = nil;

@interface TPPanel : NSObject
+ (void)save:(UIButton*)b;
+ (void)tp:(UIButton*)b;
@end

@implementation TPPanel
+ (void)save:(UIButton*)b { SavePoint((int)(b.tag - 100)); }
+ (void)tp:(UIButton*)b   { TeleportTo((int)(b.tag - 200)); }
@end

static void BuildPanel(void) {
    for (int i = 0; i < kPts; i++) {
        int row = i / 3, col = i % 3;
        CGFloat x = 12 + col * 68, y = 130 + row * 36;

        UIButton* s = [UIButton buttonWithType:UIButtonTypeCustom];
        s.frame = CGRectMake(x, y, 32, 30);
        s.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45];
        s.layer.cornerRadius = 6;
        s.titleLabel.font = [UIFont boldSystemFontOfSize:12];
        [s setTitle:[NSString stringWithFormat:@"S%d", i+1] forState:UIControlStateNormal];
        [s setTitleColor:[UIColor cyanColor] forState:UIControlStateNormal];
        s.tag = 100 + i;
        [s addTarget:[TPPanel class] action:@selector(save:) forControlEvents:UIControlEventTouchUpInside];
        [gWin addSubview:s];

        UIButton* t = [UIButton buttonWithType:UIButtonTypeCustom];
        t.frame = CGRectMake(x + 34, y, 32, 30);
        t.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45];
        t.layer.cornerRadius = 6;
        t.titleLabel.font = [UIFont boldSystemFontOfSize:12];
        [t setTitle:[NSString stringWithFormat:@"T%d", i+1] forState:UIControlStateNormal];
        [t setTitleColor:[UIColor yellowColor] forState:UIControlStateNormal];
        t.tag = 200 + i;
        [t addTarget:[TPPanel class] action:@selector(tp:) forControlEvents:UIControlEventTouchUpInside];
        [gWin addSubview:t];
    }
    NSLog(@"[TP] 面板已创建");
}

// ================== 入口 ==================
__attribute__((constructor)) static void TPInit(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        InitIl2Cpp();
        if (gImages.empty()) return;
        SetupUnity();
        for (int i = 0; kClasses[i]; i++) {
            Il2CppClass* k = FindClass(kClasses[i]);
            if (k) { gKlasses.push_back(k); NSLog(@"[TP] 类可用 %s", kClasses[i]); }
        }
        if (gKlasses.empty()) { NSLog(@"[TP] 没有实体类，退出"); return; }

        gWin = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
        gWin.windowLevel = UIWindowLevelAlert + 700;
        gWin.backgroundColor = UIColor.clearColor;
        gWin.userInteractionEnabled = YES;
        gWin.rootViewController = [[UIViewController alloc] init];
        gWin.rootViewController.view.backgroundColor = UIColor.clearColor;
        [gWin makeKeyAndVisible];
        BuildPanel();

        ScanLocal();
        NSTimer* t = [NSTimer timerWithTimeInterval:1.0 repeats:YES block:^(NSTimer* _) { ScanLocal(); }];
        [[NSRunLoop mainRunLoop] addTimer:t forMode:NSRunLoopCommonModes];
        NSLog(@"[TP] 就绪");
    });
}
