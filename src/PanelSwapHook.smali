.class public Lcom/xiaomi/fpsgraph/PanelSwapHook;
.super Lde/robv/android/xposed/XC_MethodHook;

# 挂在 LayoutInflater.inflate(int, ViewGroup, boolean) 之后：
# 如果 inflate 出来的面板是 PerformancePanelViewNew，就换成旧版 PerformancePanelView。
# 旧布局 game_toolbox_performance_panel_view (0x7f0e01df) 仍然存在于系统 APK 里。

# static fields
.field private static swapping:Z


# direct methods
.method static constructor <clinit>()V
    .registers 1

    const/4 v0, 0x0

    sput-boolean v0, Lcom/xiaomi/fpsgraph/PanelSwapHook;->swapping:Z

    return-void
.end method


.method public constructor <init>()V
    .registers 1

    invoke-direct {p0}, Lde/robv/android/xposed/XC_MethodHook;-><init>()V

    return-void
.end method


.method protected afterHookedMethod(Lde/robv/android/xposed/XC_MethodHook$MethodHookParam;)V
    .registers 10

    :try_start
    sget-boolean v0, Lcom/xiaomi/fpsgraph/PanelSwapHook;->swapping:Z

    if-eqz v0, :done

    invoke-virtual {p1}, Lde/robv/android/xposed/XC_MethodHook$MethodHookParam;->getResult()Ljava/lang/Object;

    move-result-object v0

    if-eqz v0, :done

    instance-of v1, v0, Landroid/view/View;

    if-eqz v1, :done

    invoke-virtual {v0}, Ljava/lang/Object;->getClass()Ljava/lang/Class;

    move-result-object v1

    invoke-virtual {v1}, Ljava/lang/Class;->getName()Ljava/lang/String;

    move-result-object v1

    const-string v2, "PerformancePanelViewNew"

    invoke-virtual {v1, v2}, Ljava/lang/String;->contains(Ljava/lang/CharSequence;)Z

    move-result v1

    if-eqz v1, :done

    const-string v1, "FPSGraph"

    const-string v2, "PanelSwap: swapping to old PerformancePanelView"

    invoke-static {v1, v2}, Landroid/util/Log;->i(Ljava/lang/String;Ljava/lang/String;)I

    const/4 v1, 0x1

    sput-boolean v1, Lcom/xiaomi/fpsgraph/PanelSwapHook;->swapping:Z

    check-cast v0, Landroid/view/View;

    invoke-virtual {v0}, Landroid/view/View;->getContext()Landroid/content/Context;

    move-result-object v2

    invoke-static {v2}, Landroid/view/LayoutInflater;->from(Landroid/content/Context;)Landroid/view/LayoutInflater;

    move-result-object v2

    const v3, 0x7f0e01df

    const/4 v4, 0x0

    invoke-virtual {v2, v3, v4, v4}, Landroid/view/LayoutInflater;->inflate(ILandroid/view/ViewGroup;Z)Landroid/view/View;

    move-result-object v3

    if-eqz v3, :fail

    invoke-virtual {v0}, Landroid/view/View;->getLayoutParams()Landroid/view/ViewGroup$LayoutParams;

    move-result-object v5

    invoke-virtual {v3, v5}, Landroid/view/View;->setLayoutParams(Landroid/view/ViewGroup$LayoutParams;)V

    invoke-virtual {v0}, Landroid/view/View;->getParent()Landroid/view/ViewParent;

    move-result-object v5

    if-eqz v5, :noparent

    check-cast v5, Landroid/view/ViewGroup;

    invoke-virtual {v5, v0}, Landroid/view/ViewGroup;->removeView(Landroid/view/View;)V

    invoke-virtual {v5, v3}, Landroid/view/ViewGroup;->addView(Landroid/view/View;)V

    :noparent
    invoke-virtual {p1, v3}, Lde/robv/android/xposed/XC_MethodHook$MethodHookParam;->setResult(Ljava/lang/Object;)V

    goto :release

    :fail
    const-string v5, "FPSGraph"

    const-string v6, "PanelSwap: inflate old layout failed"

    invoke-static {v5, v6}, Landroid/util/Log;->e(Ljava/lang/String;Ljava/lang/String;)I

    :release
    const/4 v5, 0x0

    sput-boolean v5, Lcom/xiaomi/fpsgraph/PanelSwapHook;->swapping:Z

    :done
    :try_end
    .catch Ljava/lang/Throwable; {:try_start .. :try_end} :catch_all

    return-void

    :catch_all
    move-exception v0

    const/4 v1, 0x0

    sput-boolean v1, Lcom/xiaomi/fpsgraph/PanelSwapHook;->swapping:Z

    return-void
.end method
