#import <UIKit/UIKit.h>
#import "AxsXiaoyuConfig.h"
#import "AxsXiaoyuPrivate.h"

// This sample matches the default SpringBoard filter. Replace both together.
%hook SpringBoard

- (void)applicationDidFinishLaunching:(id)application {
    %orig;
    if (![[AxsXiaoyuConfig axs_xiaoyu_shared] axs_xiaoyu_isEnabled]) {
        return;
    }
    // Add the plugin's launch behavior here.
}

%end

%ctor {
    @autoreleasepool {
        // Readers load a snapshot; they never write default preferences.
        [AxsXiaoyuConfig axs_xiaoyu_shared];
    }
}
