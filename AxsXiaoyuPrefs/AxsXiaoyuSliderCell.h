#pragma once

#import <Preferences/PSTableCell.h>
#import <Preferences/PSSpecifier.h>
#include <math.h>

@protocol AxsXiaoyuSliderCellHandler <NSObject>
- (double)axs_xiaoyu_sliderValueForSpecifier:(PSSpecifier *)specifier;
- (void)axs_xiaoyu_setSliderValue:(double)value specifier:(PSSpecifier *)specifier;
@end

@interface AxsXiaoyuSliderCell : PSTableCell <UITextFieldDelegate>
@property (nonatomic, weak) id<AxsXiaoyuSliderCellHandler> handler;
- (void)axs_xiaoyu_reloadState;
@end
