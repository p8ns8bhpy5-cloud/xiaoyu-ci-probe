#import "AxsXiaoyuLiveActivityModule.h"
#import "AxsXiaoyuController.h"
#import "AxsXiaoyuActivity.h"
#import "AxsXiaoyuConfig.h"
#import "AxsXiaoyuLog.h"
#import "AxsXiaoyuLiveActivityObserver.h"
#import <objc/runtime.h>
#import <objc/message.h>

@interface AxsXiaoyuLiveActivityModule ()
@property (nonatomic, strong) id activityManager;
@property (nonatomic, strong) AxsXiaoyuLiveActivityObserver *observer;
@end

@implementation AxsXiaoyuLiveActivityModule

- (void)dealloc {
    [self unsubscribe];
}

- (BOOL)wanted {
    AxsXiaoyuConfig *config = [AxsXiaoyuConfig axs_xiaoyu_shared];
    return [config axs_xiaoyu_isEnabled] && [config axs_xiaoyu_boolForKey:@"expLiveActivities" defaultValue:NO];
}

- (void)start {
    if (![self wanted]) return;
    [self subscribe];
}

#pragma mark - 订阅

- (void)subscribe {
    @try {
        Class managerClass = NSClassFromString(@"SBActivityManager");
        id manager = nil;
        if (managerClass != nil) {
            SEL sharedSel = @selector(sharedInstance);
            if ([managerClass respondsToSelector:sharedSel]) {
                manager = ((id (*)(id, SEL))objc_msgSend)(managerClass, sharedSel);
            }
            if (manager == nil) {
                SEL fallbackSel = @selector(sharedActivityManager);
                if ([managerClass respondsToSelector:fallbackSel]) {
                    manager = ((id (*)(id, SEL))objc_msgSend)(managerClass, fallbackSel);
                }
            }
        }
        if (manager == nil) {
            axs_xiaoyu_log(@"activity manager unavailable");
            return;
        }
        self.activityManager = manager;

        Protocol *protocol = objc_getProtocol("SBActivityObserver");
        Class observerClass = [AxsXiaoyuLiveActivityObserver class];
        if (protocol != NULL && !class_conformsToProtocol(observerClass, protocol)) {
            class_addProtocol(observerClass, protocol);
        }

        self.observer = [[AxsXiaoyuLiveActivityObserver alloc] init];
        self.observer.module = self;

        SEL addSel = @selector(addObserver:);
        if ([manager respondsToSelector:addSel]) {
            ((void (*)(id, SEL, id))objc_msgSend)(manager, addSel, self.observer);
            axs_xiaoyu_log(@"activity observer subscribed");
        } else {
            axs_xiaoyu_log(@"activity manager lacks addObserver:");
        }
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"activity subscribe exception: %@", e.reason);
    }
}

- (void)unsubscribe {
    @try {
        SEL removeSel = @selector(removeObserver:);
        if (self.activityManager != nil && [self.activityManager respondsToSelector:removeSel]) {
            ((void (*)(id, SEL, id))objc_msgSend)(self.activityManager, removeSel, self.observer);
        }
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"activity unsubscribe exception: %@", e.reason);
    }
    self.activityManager = nil;
    self.observer = nil;
}

#pragma mark - 回调

static id axs_kvc_safe(id object, NSString *key) {
    if (object == nil || key.length == 0) return nil;
    @try {
        if ([object respondsToSelector:NSSelectorFromString(key)]) {
            return [object valueForKey:key];
        }
    } @catch (NSException *e) {
        return nil;
    }
    return nil;
}

static NSString *axs_shortDesc(id value) {
    if (value == nil) return @"nil";
    if ([value isKindOfClass:[NSString class]]) {
        NSString *s = (NSString *)value;
        return s.length > 40 ? [[s substringToIndex:40] stringByAppendingString:@"..."] : s;
    }
    if ([value isKindOfClass:[NSNumber class]]) return [(NSNumber *)value stringValue];
    if ([value isKindOfClass:[NSArray class]]) return [NSString stringWithFormat:@"[%lu items]", (unsigned long)[(NSArray *)value count]];
    if ([value isKindOfClass:[NSDictionary class]]) return [NSString stringWithFormat:@"{keys:%@}", [(NSDictionary *)value allKeys]];
    return NSStringFromClass([value class]);
}

// 尝试把对象当作 NSData 做 plist / JSON 反序列化。
static id axs_try_parse_data(id obj) {
    if (obj == nil) return nil;
    NSData *data = nil;
    if ([obj isKindOfClass:[NSData class]]) {
        data = obj;
    } else {
        for (NSString *key in @[@"data", @"dataValue", @"rawData", @"bytes"]) {
            id v = axs_kvc_safe(obj, key);
            if ([v isKindOfClass:[NSData class]]) { data = v; break; }
        }
    }
    if (data == nil) return nil;
    NSError *err = nil;
    id parsed = [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:&err];
    if (parsed == nil) parsed = [NSJSONSerialization JSONObjectWithData:data options:0 error:&err];
    return parsed;
}

// 递归遍历容器，把叶子字符串/数字按键路径写入日志，标定活动 payload 字段。
static void axs_dump_collection(id coll, NSString *path, NSInteger depth) {
    if (depth > 2 || coll == nil) return;
    @try {
        if ([coll isKindOfClass:[NSDictionary class]]) {
            for (NSString *key in [(NSDictionary *)coll allKeys]) {
                id v = [(NSDictionary *)coll objectForKey:key];
                NSString *p = [path stringByAppendingFormat:@".%@", key];
                if ([v isKindOfClass:[NSString class]] || [v isKindOfClass:[NSNumber class]]) {
                    axs_xiaoyu_log(@"payload %@ = %@", p, v);
                } else if ([v isKindOfClass:[NSDictionary class]] || [v isKindOfClass:[NSArray class]]) {
                    axs_dump_collection(v, p, depth + 1);
                } else if ([v isKindOfClass:[NSData class]]) {
                    id parsed = axs_try_parse_data(v);
                    if (parsed != nil) axs_dump_collection(parsed, p, depth + 1);
                    else axs_xiaoyu_log(@"payload %@ = <NSData %lu>", p, (unsigned long)[(NSData *)v length]);
                } else {
                    axs_xiaoyu_log(@"payload %@ = <%@>", p, NSStringFromClass([v class]));
                }
            }
        } else if ([coll isKindOfClass:[NSArray class]]) {
            NSUInteger i = 0;
            for (id v in (NSArray *)coll) {
                axs_dump_collection(v, [path stringByAppendingFormat:@"[%lu]", (unsigned long)i], depth);
                i++;
            }
        }
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"payload dump exception @%@: %@", path, e.reason);
    }
}

// 只读探针：在系统活动对象（item/contentUpdate/content/descriptor）上探测是否已有系统
// 格式化好的标题/副标题/图标，命中即打日志，为“直接复用系统渲染内容、免逐 App 解析字段”铺路。
static void axs_probeSystemTextIcon(id obj, NSString *tag) {
    if (obj == nil) return;
    NSArray<NSString *> *textSels = @[@"title", @"subtitle", @"text", @"shortText", @"body",
        @"header", @"footer", @"primaryText", @"secondaryText", @"activityTitle",
        @"platterTitle", @"displayText", @"leadingText", @"trailingText", @"detailText"];
    NSArray<NSString *> *iconSels = @[@"icon", @"image", @"artwork", @"iconImage",
        @"glyphImage", @"imageView", @"iconView", @"glyph"];
    @try {
        for (NSString *selName in textSels) {
            SEL sel = NSSelectorFromString(selName);
            if (![obj respondsToSelector:sel]) continue;
            id v = axs_kvc_safe(obj, selName);
            if ([v isKindOfClass:[NSString class]] && [(NSString *)v length] > 0) {
                axs_xiaoyu_log(@"systemText[%@].%@ = %@", tag, selName, v);
            }
        }
        for (NSString *selName in iconSels) {
            SEL sel = NSSelectorFromString(selName);
            if (![obj respondsToSelector:sel]) continue;
            id v = axs_kvc_safe(obj, selName);
            if ([v isKindOfClass:[UIImage class]]) {
                axs_xiaoyu_log(@"systemIcon[%@].%@ = UIImage(%@)", tag, selName, NSStringFromCGSize([(UIImage *)v size]));
            } else if ([v isKindOfClass:[UIView class]]) {
                axs_xiaoyu_log(@"systemIcon[%@].%@ = %@", tag, selName, NSStringFromClass([v class]));
            }
        }
    } @catch (NSException *e) { }
}

// 只读探针：枚举对象的属性 / ivar / 字典键，输出到日志供真机标定字段路径。
// depth 控制递归层级；仅对象类型且非容器的子属性再下钻一层。
static void axs_dump_object(id obj, NSString *tag, NSInteger depth) {
    if (obj == nil) {
        axs_xiaoyu_log(@"dump[%@]: nil", tag);
        return;
    }
    NSMutableArray *bits = [NSMutableArray array];
    NSMutableArray *children = [NSMutableArray array];

    unsigned int propCount = 0;
    objc_property_t *props = class_copyPropertyList([obj class], &propCount);
    for (unsigned int i = 0; i < propCount; i++) {
        NSString *key = [NSString stringWithUTF8String:property_getName(props[i])];
        id val = nil;
        @try { val = [obj valueForKey:key]; } @catch (NSException *e) { val = nil; }
        [bits addObject:[NSString stringWithFormat:@"%@=%@", key, axs_shortDesc(val)]];
        if (depth < 1 && val != nil && ![val isKindOfClass:[NSString class]]
            && ![val isKindOfClass:[NSNumber class]] && ![val isKindOfClass:[NSArray class]]
            && ![val isKindOfClass:[NSDictionary class]] && ![val isKindOfClass:[NSData class]]) {
            [children addObject:@[key, val]];
        }
    }
    if (props) free(props);

    unsigned int ivarCount = 0;
    Ivar *ivars = class_copyIvarList([obj class], &ivarCount);
    for (unsigned int i = 0; i < ivarCount; i++) {
        // 仅对 OC 对象类型 ivar 取值；非对象（数值/结构体/指针）位直接跳过，
        // 避免 object_getIvar 把非对象位当 id 再向其发消息触发野指针崩溃。
        const char *typeEncoding = ivar_getTypeEncoding(ivars[i]);
        if (typeEncoding == NULL || typeEncoding[0] != '@') continue;
        NSString *key = [NSString stringWithUTF8String:ivar_getName(ivars[i])];
        id val = nil;
        @try { val = object_getIvar(obj, ivars[i]); } @catch (NSException *e) { val = nil; }
        [bits addObject:[NSString stringWithFormat:@"%@=%@", key, axs_shortDesc(val)]];
    }
    if (ivars) free(ivars);

    if ([obj isKindOfClass:[NSDictionary class]]) {
        [bits addObject:[NSString stringWithFormat:@"dictKeys=%@", [(NSDictionary *)obj allKeys]]];
    }
    axs_xiaoyu_log(@"dump[%@] class=%@ :: %@", tag, NSStringFromClass([obj class]), [bits componentsJoinedByString:@", "]);

    for (NSArray *pair in children) {
        axs_dump_object(pair[1], [NSString stringWithFormat:@"%@.%@", tag, pair[0]], depth + 1);
    }
}

- (void)itemChanged:(id)item ended:(BOOL)ended {
    if (item == nil) return;
    @try {
        id descriptor = axs_kvc_safe(item, @"descriptor");
        id contentUpdate = axs_kvc_safe(item, @"contentUpdate");
        id activityContent = axs_kvc_safe(contentUpdate, @"content");
        id descriptorData = axs_kvc_safe(descriptor, @"descriptorData");
        id contentData = axs_kvc_safe(activityContent, @"contentData");
        NSString *activityIdentifier = [axs_kvc_safe(descriptor, @"activityIdentifier") isKindOfClass:[NSString class]]
            ? axs_kvc_safe(descriptor, @"activityIdentifier") : nil;
        NSString *identifier = [axs_kvc_safe(item, @"identifier") isKindOfClass:[NSString class]]
            ? axs_kvc_safe(item, @"identifier") : nil;
        if (activityIdentifier.length == 0) {
            activityIdentifier = identifier;
        }

        NSString *bundle = [self bundleForItem:item descriptor:descriptor contentUpdate:contentUpdate];

        // 系统音乐实时活动（MediaRemoteUI）由 MediaModule 经 NowPlaying 统一接管；
        // 这里不再镜像它的 KVC 文本，避免把当前歌词行误当成歌名上岛。
        if ([bundle isEqualToString:@"com.apple.MediaRemoteUI"]) {
            if (activityIdentifier.length > 0) {
                [self.controller removeActivityWithIdentifier:activityIdentifier];
            }
            return;
        }

        if (ended) {
            if (activityIdentifier.length > 0) {
                [self.controller removeActivityWithIdentifier:activityIdentifier];
            }
            return;
        }

        // 只读探针：枚举 item / descriptor / contentUpdate 的属性与 ivar，供真机标定 bundleID 与短文本字段路径。
        axs_dump_object(item, @"item", 0);
        axs_dump_object(descriptor, @"descriptor", 0);
        axs_dump_object(contentUpdate, @"contentUpdate", 0);
        axs_dump_object(activityContent, @"content", 0);
        axs_dump_object(descriptorData, @"descriptorData", 0);
        axs_dump_object(contentData, @"contentData", 0);

        id parsedDescriptor = axs_try_parse_data(descriptorData);
        id parsedContent = axs_try_parse_data(contentData);
        axs_dump_collection(parsedDescriptor, @"descriptorData", 0);
        axs_dump_collection(parsedContent, @"contentData", 0);
        // 探测系统对象上现成的标题/图标字段。
        axs_probeSystemTextIcon(item, @"item");
        axs_probeSystemTextIcon(contentUpdate, @"contentUpdate");
        axs_probeSystemTextIcon(activityContent, @"content");
        axs_probeSystemTextIcon(descriptor, @"descriptor");
        axs_xiaoyu_log(@"activity update: id=%@ bundle=%@", activityIdentifier, bundle);

        NSString *appName = [self nameForBundle:bundle];
        UIImage *icon = [self iconForBundle:bundle];

        // 导航短文本（转向/距离/地址）：在 content / contentUpdate / 解析 payload 上保守探测已知文本键。
        NSString *shortText = [self shortTextFromContent:activityContent contentUpdate:contentUpdate parsedContent:parsedContent parsedDescriptor:parsedDescriptor];
        // 距离/道路/转向：按 bundle 显式路由，避免某家私有字段名误命中另一家 payload 而返回空结果。
        NSDictionary *guide = nil;
        if ([bundle isEqualToString:@"com.tencent.sosomap"]) {
            guide = [self tencentGuideFromParsedContent:parsedContent];
        } else if ([bundle isEqualToString:@"com.autonavi.amap"]) {
            guide = [self amapGuideFromParsedContent:parsedContent];
        } else if ([bundle isEqualToString:@"com.baidu.map"]) {
            guide = [self guideFromParsedContent:parsedContent];
        } else {
            guide = [self guideFromParsedContent:parsedContent];
            if (guide == nil) guide = [self amapGuideFromParsedContent:parsedContent];
            if (guide == nil) guide = [self tencentGuideFromParsedContent:parsedContent];
            if (guide == nil) guide = [self genericGuideFromParsedContent:parsedContent];
        }

        AxsXiaoyuActivity *activity = [[AxsXiaoyuActivity alloc] init];
        activity.identifier = activityIdentifier.length > 0 ? activityIdentifier : [@"activity-" stringByAppendingString:[[NSUUID UUID] UUIDString]];
        activity.kind = AxsXiaoyuActivityKindCompact;
        if (guide != nil) {
            // 导航：主显剩余距离，副行显示转向+道路。
            activity.title = guide[@"distance"];
            activity.subtitle = guide[@"road"];
            activity.leadingText = guide[@"turn"];
        } else if (shortText.length > 0) {
            activity.title = shortText;
            activity.subtitle = appName;
        } else {
            activity.title = appName.length > 0 ? appName : (bundle.length > 0 ? bundle : @"实时活动");
        }
        activity.shortText = shortText;
        activity.icon = icon;
        activity.launchBundleIdentifier = bundle;
        if (bundle.length > 0) {
            activity.owningBundleIdentifiers = @[bundle];
        } else {
            activity.owningBundleIdentifiers = @[];
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            [self.controller updateActivity:activity];
        });
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"activity itemChanged exception: %@", e.reason);
    }
}

// 在解析后的字典/数组里递归收集全部字符串。
- (void)axs_collectStrings:(id)coll into:(NSMutableArray<NSString *> *)out depth:(NSInteger)depth {
    if (depth > 4 || coll == nil) return;
    @try {
        if ([coll isKindOfClass:[NSString class]]) {
            NSString *s = [(NSString *)coll stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if (s.length > 0) [out addObject:s];
        } else if ([coll isKindOfClass:[NSDictionary class]]) {
            for (id v in [(NSDictionary *)coll allValues]) {
                [self axs_collectStrings:v into:out depth:depth + 1];
            }
        } else if ([coll isKindOfClass:[NSArray class]]) {
            for (id v in (NSArray *)coll) {
                [self axs_collectStrings:v into:out depth:depth + 1];
            }
        }
    } @catch (NSException *e) { }
}

// 从解析后的字典取字符串：NSString 原样，NSNumber 转字符串，其余返回 nil。
static NSString *axs_navString(id v) {
    if ([v isKindOfClass:[NSString class]]) {
        NSString *s = [(NSString *)v stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        return s.length > 0 ? s : nil;
    }
    if ([v isKindOfClass:[NSNumber class]]) {
        return [(NSNumber *)v stringValue];
    }
    return nil;
}

// 判断是否为规划/加载阶段的占位提示句，不是道路名。
static BOOL axs_navIsPlaceholder(NSString *s) {    if (s.length == 0) return YES;
    NSString *trim = [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if ([trim isEqualToString:@"0"] || [trim isEqualToString:@"0.0"] || [trim isEqualToString:@"0.00"]) return YES;
    NSArray *bad = @[@"正在", @"规划", @"请求", @"路线", @"信息", @"导航", @"准备", @"等待"];
    for (NSString *b in bad) {
        if ([s containsString:b]) return YES;
    }
    return NO;
}

// 高德 AMapNaviIconType 权威枚举（iOS SDK 头文件）映射到岛内通用转向类别。
// 仅覆盖可由 SF Symbol 表达的主方向；环岛/设施/人行等统一回退直行箭头。
static NSString *axs_amapTurnForIconType(NSInteger t) {
    switch (t) {
        case 2:  return @"left";    // 左转
        case 4:  return @"left";     // 左前方
        case 8:  return @"left";     // 左转掉头
        case 3:  return @"right";    // 右转
        case 5:  return @"right";    // 右前方
        case 7:  return @"right";    // 右后方
        case 9:
        case 20: return @"straight";// 直行 / 顺行
        case 15: return @"arrive";   // 到达目的地
        default: return @"straight"; // 6/10/11/12/13/14/16/21+ 设施环岛人行，兜底直行
    }
}

// 动作中文文本兜底转向映射（高德 nextAction / 腾讯 actionText）。
static NSString *axs_navTurnFromActionText(NSString *action) {
    if (action.length == 0) return nil;
    if ([action containsString:@"右转"]) return @"right";
    if ([action containsString:@"掉头"]) return @"left";
    if ([action containsString:@"左转"]) return @"left";
    if ([action containsString:@"直行"] || [action containsString:@"顺行"]) return @"straight";
    if ([action containsString:@"到达"] || [action containsString:@"终点"]) return @"arrive";
    return nil; // “进入 / 驶入”等不构成主方向，交给图标枚举判定
}

// 在嵌套字典/数组里递归查找首个含指定键（任一非空）的字典，兼容顶层包一层数组的 payload。
static NSDictionary *axs_navFindDict(id coll, NSSet<NSString *> *keys, NSInteger depth) {
    if (depth > 5 || coll == nil) return nil;
    @try {
        if ([coll isKindOfClass:[NSDictionary class]]) {
            NSDictionary *d = (NSDictionary *)coll;
            for (NSString *k in keys) {
                if (d[k] != nil) return d;
            }
            for (id v in [d allValues]) {
                NSDictionary *hit = axs_navFindDict(v, keys, depth + 1);
                if (hit != nil) return hit;
            }
        } else if ([coll isKindOfClass:[NSArray class]]) {
            for (id v in (NSArray *)coll) {
                NSDictionary *hit = axs_navFindDict(v, keys, depth + 1);
                if (hit != nil) return hit;
            }
        }
    } @catch (NSException *e) { }
    return nil;
}

// 高德地图（com.autonavi.amap）实时活动字段：distance/unit 距离、nextTarget 道路、nextAction 转向。
- (NSDictionary *)amapGuideFromParsedContent:(id)parsedContent {
    if (parsedContent == nil) return nil;
    NSSet<NSString *> *keys = [NSSet setWithObjects:@"distance", @"nextTarget", @"unit", @"nextAction", @"action", @"iconType", nil];
    NSDictionary *dict = axs_navFindDict(parsedContent, keys, 0);
    if (dict == nil) return nil;

    NSString *distNum = axs_navString(dict[@"distance"]) ?: @"";
    NSString *unit = axs_navString(dict[@"unit"]) ?: @"";
    NSString *prefix = axs_navString(dict[@"distancePrefix"]) ?: @"";
    NSString *suffix = axs_navString(dict[@"distanceSuffix"]) ?: @"";
    NSArray<NSString *> *roadCandidates = @[
        axs_navString(dict[@"nextTarget"]) ?: @"", axs_navString(dict[@"target"]) ?: @"",
        axs_navString(dict[@"gate"]) ?: @"", axs_navString(dict[@"desc"]) ?: @""
    ];
    NSString *road = nil;
    for (NSString *c in roadCandidates) {
        if (c.length > 0 && !axs_navIsPlaceholder(c)) { road = c; break; }
    }
    NSString *action = axs_navString(dict[@"nextAction"]) ?: axs_navString(dict[@"action"]) ?: @"";
    id iconType = dict[@"iconType"];

    NSString *distance = [NSString stringWithFormat:@"%@%@%@%@", prefix, distNum, unit, suffix];
    if (distance.length == 0) distance = nil;

    // 转向优先按高德 iconType 权威枚举；-9999 / LLONG_MAX 为无图标占位，回退动作文本。
    NSString *turn = nil;
    NSInteger iconValue = -1;
    if ([iconType isKindOfClass:[NSNumber class]]) {
        iconValue = [(NSNumber *)iconType integerValue];
    } else if (iconType != nil) {
        iconValue = [axs_navString(iconType) integerValue];
    }
    if (iconValue != -9999 && iconValue != 9223372036854775807 && iconValue != 0) {
        turn = axs_amapTurnForIconType(iconValue);
    }
    if (turn == nil) {
        turn = axs_navTurnFromActionText(action);
    }
    axs_xiaoyu_log(@"amap guide: distance=%@ road=%@ action=%@ iconType=%ld turn=%@", distance, road, action, (long)iconValue, turn);
    if (distance.length == 0 && road.length == 0) return nil;
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    if (distance.length > 0) result[@"distance"] = distance;
    if (road.length > 0) result[@"road"] = road;
    if (turn.length > 0) result[@"turn"] = turn;
    return result;
}

// 腾讯地图（com.tencent.sosomap）实时活动字段：naviInfo.distanceFirstStr/SecondStr 距离、roadName 道路、actionText 转向。
- (NSDictionary *)tencentGuideFromParsedContent:(id)parsedContent {
    if (parsedContent == nil) return nil;
    NSSet<NSString *> *keys = [NSSet setWithObjects:@"roadName", @"distanceFirstStr", @"actionText", @"distanceMeters", nil];
    NSDictionary *dict = axs_navFindDict(parsedContent, keys, 0);
    if (dict == nil) return nil;

    NSString *first = axs_navString(dict[@"distanceFirstStr"]) ?: @"";
    NSString *second = axs_navString(dict[@"distanceSecondStr"]) ?: @"";
    NSString *meters = axs_navString(dict[@"distanceMeters"]) ?: @"";
    NSString *distance = first.length > 0 ? [NSString stringWithFormat:@"%@%@", first, second] : (meters.length > 0 ? [NSString stringWithFormat:@"%@米", meters] : nil);

    NSString *road = axs_navString(dict[@"roadName"]);
    if (axs_navIsPlaceholder(road)) road = nil;

    NSString *action = axs_navString(dict[@"actionText"]) ?: @"";
    NSString *iconName = axs_navString(dict[@"actionIconImage"]) ?: @"";
    // 真机样本标定：navi_icon_2 对应“进入/直行”；其余编号缺样本仍按动作文本兜底，不臆造。
    NSString *turn = nil;
    if ([iconName isEqualToString:@"navi_icon_2"]) {
        turn = @"straight";
    } else {
        turn = axs_navTurnFromActionText(action);
    }
    axs_xiaoyu_log(@"tencent guide: distance=%@ road=%@ action=%@ actionIcon=%@ isCalculating=%@",
                       distance, road, action, iconName, dict[@"isCalculating"]);
    if (distance.length == 0 && road.length == 0) return nil;
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    if (distance.length > 0) result[@"distance"] = distance;
    if (road.length > 0) result[@"road"] = road;
    if (turn.length > 0) result[@"turn"] = turn;
    return result;
}

// 通用导航兜底：不依赖百度 guideModel 私有字段，按文本模式从 payload 字符串里
// 识别距离 / 道路 / 转向，供腾讯、苹果地图等其他导航退化为基础导航胶囊。
- (NSDictionary *)genericGuideFromParsedContent:(id)parsedContent {
    if (parsedContent == nil) return nil;
    NSMutableArray<NSString *> *strings = [NSMutableArray array];
    [self axs_collectStrings:parsedContent into:strings depth:0];
    if (strings.count == 0) return nil;

    NSRegularExpression *distRe = [NSRegularExpression regularExpressionWithPattern:@"^\\s*\\d+(\\.\\d+)?\\s*(米|公里|千米|m|km|英里|英尺|丈)\\s*$" options:0 error:nil];
    NSRegularExpression *numRe = [NSRegularExpression regularExpressionWithPattern:@"^\\s*\\d+(\\.\\d+)?\\s*$" options:0 error:nil];
    NSArray<NSString *> *units = @[@"米", @"公里", @"千米", @"m", @"km", @"英里", @"英尺", @"丈"];
    NSString *distance = nil;
    NSString *road = nil;
    NSString *turn = nil;
    NSString *pureNum = nil;
    NSString *unitStr = nil;
    for (NSString *s in strings) {
        if (turn == nil) {
            if ([s containsString:@"右转"]) turn = @"right";
            else if ([s containsString:@"左转"] || [s containsString:@"掉头"]) turn = @"left";
            else if ([s containsString:@"直行"]) turn = @"straight";
            else if ([s containsString:@"到达"] || [s containsString:@"终点"]) turn = @"arrive";
        }
        if (distance == nil && distRe != nil && [distRe numberOfMatchesInString:s options:0 range:NSMakeRange(0, s.length)] > 0) {
            distance = s;
            continue;
        }
        if (pureNum == nil && numRe != nil && [numRe numberOfMatchesInString:s options:0 range:NSMakeRange(0, s.length)] > 0) {
            pureNum = s;
        }
        if (unitStr == nil && [units containsObject:s]) {
            unitStr = s;
        }
        if (road == nil) {
            BOOL isRoad = [s rangeOfString:@"路"].location != NSNotFound || [s rangeOfString:@"街"].location != NSNotFound
                || [s rangeOfString:@"大道"].location != NSNotFound || [s rangeOfString:@"巷"].location != NSNotFound
                || [s rangeOfString:@"道"].location != NSNotFound || [s rangeOfString:@"桥"].location != NSNotFound
                || [s rangeOfString:@"高速"].location != NSNotFound || [s rangeOfString:@"出口"].location != NSNotFound;
            BOOL hasTurnWord = [s rangeOfString:@"左转"].location != NSNotFound || [s rangeOfString:@"右转"].location != NSNotFound
                || [s rangeOfString:@"直行"].location != NSNotFound || [s rangeOfString:@"进入"].location != NSNotFound;
            if (isRoad && !hasTurnWord && ![s hasPrefix:@"正在"]) road = s;
        }
    }
    if (distance == nil && pureNum.length > 0 && unitStr.length > 0) {
        distance = [NSString stringWithFormat:@"%@%@", pureNum, unitStr];
    }
    if (distance.length == 0 && road.length == 0) return nil;
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    if (distance.length > 0) result[@"distance"] = distance;
    if (road.length > 0) result[@"road"] = road;
    if (turn.length > 0) result[@"turn"] = turn;
    axs_xiaoyu_log(@"generic guide: distance=%@ road=%@ turn=%@ strings=%@", distance, road, turn, strings);
    return result;
}

// 从解析后的 contentData 提取百度地图导航 guideModel（距离/道路/转向图标）。
- (NSDictionary *)guideFromParsedContent:(id)parsedContent {
    if (parsedContent == nil) return nil;
    NSDictionary *container = axs_navFindDict(parsedContent, [NSSet setWithObject:@"guideModel"], 0) ?: [parsedContent isKindOfClass:[NSDictionary class]] ? parsedContent : nil;
    id guide = [container objectForKey:@"guideModel"];
    if (![guide isKindOfClass:[NSDictionary class]]) guide = container;
    if (![guide isKindOfClass:[NSDictionary class]]) return nil;
    NSString *(^str)(NSString *) = ^NSString *(NSString *key) {
        id v = [(NSDictionary *)guide objectForKey:key];
        return [v isKindOfClass:[NSString class]] && [(NSString *)v length] > 0 ? v : nil;
    };
    NSString *num = str(@"remainDistNumStr");
    NSString *unit = str(@"remainDistUnitStr");
    NSString *cohesive = str(@"cohesiveWord");
    NSString *supplement = str(@"supplementWord");
    NSString *turn = str(@"turnIconStr");
    NSString *distance = [NSString stringWithFormat:@"%@%@", num ?: @"", unit ?: @""];
    NSString *road = [NSString stringWithFormat:@"%@%@", cohesive ?: @"", supplement ?: @""];
    if (distance.length == 0 && road.length == 0) return nil;
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    if (distance.length > 0) result[@"distance"] = distance;
    if (road.length > 0) result[@"road"] = road;
    if (turn.length > 0) result[@"turn"] = turn;
    return result;
}

// 在解析后的字典/数组里递归按键名匹配，返回命中的导航短文本。
- (NSString *)axs_findStringInCollection:(id)coll keys:(NSArray *)keys depth:(NSInteger)depth {
    if (depth > 3 || coll == nil) return nil;
    @try {
        if ([coll isKindOfClass:[NSDictionary class]]) {
            for (NSString *key in [(NSDictionary *)coll allKeys]) {
                id v = [(NSDictionary *)coll objectForKey:key];
                if ([v isKindOfClass:[NSString class]] && [(NSString *)v length] > 0 && [keys containsObject:key]) {
                    return v;
                }
                if ([v isKindOfClass:[NSDictionary class]] || [v isKindOfClass:[NSArray class]]) {
                    NSString *hit = [self axs_findStringInCollection:v keys:keys depth:depth + 1];
                    if (hit != nil) return hit;
                }
            }
        } else if ([coll isKindOfClass:[NSArray class]]) {
            for (id v in (NSArray *)coll) {
                NSString *hit = [self axs_findStringInCollection:v keys:keys depth:depth + 1];
                if (hit != nil) return hit;
            }
        }
    } @catch (NSException *e) { }
    return nil;
}

// 从活动 content / contentUpdate / 解析 payload 保守提取导航短文本（转向/距离/地址）。
- (NSString *)shortTextFromContent:(id)content contentUpdate:(id)contentUpdate parsedContent:(id)parsedContent parsedDescriptor:(id)parsedDescriptor {
    NSArray *textKeys = @[@"shortText", @"text", @"leadingText", @"title", @"body", @"header", @"subtitle", @"address", @"footnote", @"destination", @"distance", @"maneuver", @"turn", @"etaText", @"primaryText", @"secondaryText", @"navText"];
    NSMutableArray *sources = [NSMutableArray array];
    if (content != nil) [sources addObject:content];
    if (contentUpdate != nil) [sources addObject:contentUpdate];
    for (id source in sources) {
        if (source == nil) continue;
        for (NSString *key in textKeys) {
            id v = axs_kvc_safe(source, key);
            if ([v isKindOfClass:[NSString class]] && [(NSString *)v length] > 0) {
                axs_xiaoyu_log(@"shortText hit: source=%@ key=%@ value=%@", NSStringFromClass([source class]), key, v);
                return v;
            }
        }
    }
    NSMutableArray *colls = [NSMutableArray array];
    if (parsedContent != nil) [colls addObject:parsedContent];
    if (parsedDescriptor != nil) [colls addObject:parsedDescriptor];
    for (id coll in colls) {
        NSString *hit = [self axs_findStringInCollection:coll keys:textKeys depth:0];
        if (hit != nil) {
            axs_xiaoyu_log(@"shortText hit: parsedColl=%@ value=%@", NSStringFromClass([coll class]), hit);
            return hit;
        }
    }
    return nil;
}

- (NSString *)bundleForItem:(id)item descriptor:(id)descriptor contentUpdate:(id)contentUpdate {
    NSArray *(^ownersOf)(id) = ^NSArray *(id source) {
        id owners = [axs_kvc_safe(source, @"owningBundleIdentifiers") isKindOfClass:[NSArray class]]
            ? axs_kvc_safe(source, @"owningBundleIdentifiers") : nil;
        return owners;
    };
    NSString *(^stringOf)(id, NSString *) = ^NSString *(id source, NSString *key) {
        id value = axs_kvc_safe(source, key);
        return [value isKindOfClass:[NSString class]] && [(NSString *)value length] > 0 ? value : nil;
    };

    NSMutableArray *sources = [NSMutableArray array];
    if (descriptor != nil) [sources addObject:descriptor];
    if (contentUpdate != nil) [sources addObject:contentUpdate];
    if (item != nil) [sources addObject:item];
    for (id source in sources) {
        NSArray *owners = ownersOf(source);
        for (id owner in owners) {
            if ([owner isKindOfClass:[NSString class]] && [(NSString *)owner length] > 0) {
                return owner;
            }
        }
    }
    NSArray *bundleKeys = @[@"bundleIdentifier", @"platterTargetBundleIdentifier", @"targetBundleIdentifier"];
    for (id source in sources) {
        for (NSString *key in bundleKeys) {
            NSString *bundle = stringOf(source, key);
            if (bundle.length > 0) return bundle;
        }
    }
    return nil;
}

#pragma mark - App 名 / 图标

- (NSString *)nameForBundle:(NSString *)bundle {
    if (bundle.length == 0) return nil;
    @try {
        Class workspaceClass = NSClassFromString(@"LSApplicationWorkspace");
        if (workspaceClass == nil) { axs_xiaoyu_log(@"name probe: workspace class nil for %@", bundle); return nil; }
        id workspace = ((id (*)(id, SEL))objc_msgSend)(workspaceClass, @selector(defaultWorkspace));
        if (workspace == nil) { axs_xiaoyu_log(@"name probe: workspace nil for %@", bundle); return nil; }

        NSArray *lookupSelNames = @[@"lookupAppWithIdentifier:", @"applicationProxyForIdentifier:", @"applicationForBundleIdentifier:", @"proxyForIdentifier:"];
        NSArray *nameSelNames = @[@"localizedName", @"name", @"displayName"];
        for (NSString *selName in lookupSelNames) {
            SEL lookupSel = NSSelectorFromString(selName);
            if (![workspace respondsToSelector:lookupSel]) continue;
            id proxy = ((id (*)(id, SEL, id))objc_msgSend)(workspace, lookupSel, bundle);
            for (NSString *nameSelName in nameSelNames) {
                SEL nameSel = NSSelectorFromString(nameSelName);
                if ([proxy respondsToSelector:nameSel]) {
                    NSString *name = ((NSString * (*)(id, SEL))objc_msgSend)(proxy, nameSel);
                    if ([name isKindOfClass:[NSString class]] && name.length > 0) {
                        axs_xiaoyu_log(@"name probe: bundle=%@ via=%@ proxy=%@ name=%@", bundle, selName, NSStringFromClass([proxy class]), name);
                        return name;
                    }
                }
            }
            axs_xiaoyu_log(@"name probe: bundle=%@ via=%@ proxy=%@ (no name)", bundle, selName, proxy ? NSStringFromClass([proxy class]) : @"nil");
        }
        axs_xiaoyu_log(@"name probe: no lookup selector responds for %@", bundle);
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"name probe exception: %@", e.reason);
    }
    return nil;
}

- (UIImage *)iconForBundle:(NSString *)bundle {
    if (bundle.length == 0) return nil;
    @try {
        NSArray *iconClasses = @[@"SBIconController", @"SBIconModel", @"SBApplicationIconController"];
        NSArray *iconSelNames = @[
            @"_applicationIconImageForBundleIdentifier:format:scale:",
            @"applicationIconImageForBundleIdentifier:format:scale:",
            @"iconImageForBundleIdentifier:scale:",
            @"iconForBundleIdentifier:"
        ];
        for (NSString *className in iconClasses) {
            Class cls = NSClassFromString(className);
            if (cls == nil) { axs_xiaoyu_log(@"icon probe: class %@ nil", className); continue; }
            // 单例候选：sharedIconController / sharedInstance / 类方法自身。
            id target = cls;
            for (NSString *sharedName in @[@"sharedIconController", @"sharedInstance", @"sharedController"]) {
                SEL sharedSel = NSSelectorFromString(sharedName);
                if ([cls respondsToSelector:sharedSel]) { target = ((id (*)(id, SEL))objc_msgSend)(cls, sharedSel); break; }
            }
            for (NSString *selName in iconSelNames) {
                SEL iconSel = NSSelectorFromString(selName);
                if (![target respondsToSelector:iconSel]) continue;
                UIImage *icon = nil;
                if ([selName hasSuffix:@"format:scale:"]) {
                    UIImage *(*msg)(id, SEL, id, NSUInteger, CGFloat) = (void *)objc_msgSend;
                    icon = msg(target, iconSel, bundle, 0, [UIScreen mainScreen].scale);
                } else if ([selName hasSuffix:@"scale:"]) {
                    UIImage *(*msg)(id, SEL, id, CGFloat) = (void *)objc_msgSend;
                    icon = msg(target, iconSel, bundle, [UIScreen mainScreen].scale);
                } else {
                    UIImage *(*msg)(id, SEL, id) = (void *)objc_msgSend;
                    icon = msg(target, iconSel, bundle);
                }
                axs_xiaoyu_log(@"icon probe: %@ via=%@ bundle=%@ image=%@", className, selName, bundle, icon ? @"yes" : @"nil");
                if ([icon isKindOfClass:[UIImage class]]) return icon;
            }
        }
    } @catch (NSException *e) {
        axs_xiaoyu_log(@"icon probe exception: %@", e.reason);
    }
    return nil;
}

@end
