#import "AxsXiaoyuActivity.h"

@implementation AxsXiaoyuActivity

- (instancetype)init {
    self = [super init];
    if (self) {
        _kind = AxsXiaoyuActivityKindCompact;
        _priority = 0;
        _duration = 0;
        _staysUntilDismissed = NO;
        _ringProgress = 0;
        _pulsesIcon = NO;
        _centersGlyph = NO;
        _playing = NO;
        _followsMusic = NO;
        _mediaDuration = 0;
        _mediaElapsed = 0;
        _mediaTimestamp = 0;
        _mediaRate = 1;
        _clockCountsDown = NO;
        _clockTotalDuration = 0;
        _expandedStyle = 0;
        _prefersExpanded = NO;
        _pinsExpanded = NO;
        _hostedContentSize = CGSizeZero;
        _callMuted = NO;
        _callCanMute = NO;
        _biometricState = 0;
        _biometricTouchID = NO;
    }
    return self;
}

@end
