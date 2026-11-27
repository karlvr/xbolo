//
//  GSRobotExternal.m
//  BoloKit
//
//  Created by C.W. Betts on 6/11/18.
//  Copyright © 2018 Robert Chrzanowski. All rights reserved.
//

#import <Foundation/Foundation.h>
#import "GSRobotExternal.h"

@implementation GSRobotMessage
- (instancetype)init
{
  if (self = [super init]) {
    _text = @"";
  }
  return self;
}

@end

@implementation GSRobotGameState
- (instancetype)init
{
  if (self = [super init]) {
    _chatmessages = @[];
    _playernames = @[];
    _nearestbase = -1;
  }
  return self;
}

@end

@implementation GSRobotOutgoingMessage
- (instancetype)initWithText: (NSString *)text recipients: (GSRobotMessageRecipients)recipients
{
  if (self = [super init]) {
    _text = [text copy];
    _recipients = recipients;
  }
  return self;
}

@end

@implementation GSRobotCommandState
- (instancetype)init
{
  if (self = [super init]) {
    _buildercommand = BUILDERNILL;
    _playersToAllyWith = @[];
    _playersToLeaveAllianceWith = @[];
    _messagestosend = @[];
  }
  return self;
}

@end
