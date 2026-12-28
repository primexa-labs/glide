#import "Chrome.h"
// Never fall back to a global key when a specific player is selected.
static BOOL playbackLabel(NSString *label){
 if(![label isKindOfClass:NSString.class])return NO;
 NSString *s=[[label stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] lowercaseString];
 return [@[@"play",@"pause",@"play (k)",@"pause (k)",@"play/pause",@"play or pause",@"resume playback",@"pause playback"] containsObject:s];
}
static id attribute(AXUIElementRef element,CFStringRef name){
 CFTypeRef value=NULL;
 AXUIElementCopyAttributeValue(element,name,&value);
 return CFBridgingRelease(value);
}
// Only press an unambiguous playback control in the selected app's main window.
static BOOL pressPlayback(pid_t pid){
 if(!AXIsProcessTrusted())return NO;
 AXUIElementRef root=AXUIElementCreateApplication(pid);
 AXUIElementSetMessagingTimeout(root,.12);
 id window=attribute(root,kAXMainWindowAttribute);
 CFRelease(root);
 if(!window)return NO;
 NSMutableArray *queue=[NSMutableArray arrayWithObject:window];
 id button=nil;
 double deadline=NSProcessInfo.processInfo.systemUptime+.65;
 for(NSUInteger i=0;i<queue.count;i++){
  if(i>=1800||NSProcessInfo.processInfo.systemUptime>deadline)return NO;
  AXUIElementRef node=(__bridge AXUIElementRef)queue[i];
  if([attribute(node,kAXRoleAttribute) isEqual:@"AXButton"]){
   if(playbackLabel(attribute(node,kAXDescriptionAttribute))||playbackLabel(attribute(node,kAXTitleAttribute))){
    if(button)return NO;
    button=queue[i];
   }
   continue;
  }
  NSArray *kids=attribute(node,kAXChildrenAttribute);
  if(kids.count)[queue addObjectsFromArray:kids];
 }
 pid_t actual=0;
 if(!button||AXUIElementGetPid((__bridge AXUIElementRef)button,&actual)||actual!=pid)return NO;
 return AXUIElementPerformAction((__bridge AXUIElementRef)button,kAXPressAction)==kAXErrorSuccess;
}
static OSType playbackClass(NSString *key){
 if([key isEqual:@"com.spotify.client"])return 'spfy';
 if([key isEqual:@"com.apple.Music"])return 'hook';
 return 0;
}
static void toggleSelected(Channel *channel){
#ifdef TEST
 extern NSString *testTarget;
 testTarget=channel.key;
#else
 NSRunningApplication *app=[NSRunningApplication runningApplicationsWithBundleIdentifier:channel.key].firstObject;
 unsigned token=hudGeneration;
 if(!playerQueue)playerQueue=dispatch_queue_create("tech.primexa.glide.players",DISPATCH_QUEUE_SERIAL);
 dispatch_async(playerQueue,^{
  BOOL ok=NO;
  if(app&&!app.terminated){
   OSType cls=playbackClass(channel.key);
   if(cls){
    AE *target=[AE descriptorWithProcessIdentifier:app.processIdentifier];
    AE *event=[AE appleEventWithEventClass:cls eventID:'PlPs' targetDescriptor:target returnID:kAutoGenerateReturnID transactionID:kAnyTransactionID];
    AE *reply=[event sendEventWithOptions:NSAppleEventSendWaitForReply timeout:2 error:NULL];
    ok=reply&&![reply paramDescriptorForKeyword:'errn'].int32Value;
   }else if([channel.key isEqual:@"com.google.Chrome"]){
    ok=chromeSession();
   }else ok=pressPlayback(app.processIdentifier);
  }
  if(!ok)dispatch_async(dispatch_get_main_queue(),^{
   if(owner||token!=hudGeneration||selected!=channel)return;
   side=2;level=[channel.key isEqual:@"com.google.Chrome"]?-3:-1;render();side=0;
   dispatch_after(dispatch_time(DISPATCH_TIME_NOW,1500*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
    if(token==hudGeneration&&!owner)[hud orderOut:nil];
   });
  });
 });
#endif
}
