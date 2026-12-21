#import "AxsXiaoyuLog.h"
#import "AxsXiaoyuPaths.h"

NSString *axs_xiaoyu_logPath(void) {
    NSString *dir = [axs_xiaoyu_preferencesPath() stringByDeletingLastPathComponent];
    return [dir stringByAppendingPathComponent:@"com.axs.xiaoyu.trace.log"];
}

void axs_xiaoyu_log(NSString *format, ...) {
    if (format == nil) return;
    va_list args;
    va_start(args, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);

    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.dateFormat = @"HH:mm:ss.SSS";
    NSString *line = [NSString stringWithFormat:@"[%@] %@\n", [formatter stringFromDate:[NSDate date]], message];

    @try {
        NSString *path = axs_xiaoyu_logPath();
        NSFileManager *manager = [NSFileManager defaultManager];
        if (![manager fileExistsAtPath:path]) {
            [manager createDirectoryAtPath:[path stringByDeletingLastPathComponent]
                withIntermediateDirectories:YES attributes:nil error:nil];
            [line writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil];
        } else {
            NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:path];
            if (handle != nil) {
                [handle seekToEndOfFile];
                [handle writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
                [handle closeFile];
            }
        }
    } @catch (NSException *e) {
        // 日志失败不影响主流程。
    }
}
