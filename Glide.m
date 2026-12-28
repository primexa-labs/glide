#import <AudioToolbox/AudioHardwareService.h>
#import <Cocoa/Cocoa.h>
#import <CoreAudio/CoreAudio.h>
#import <dlfcn.h>
#import <stdatomic.h>
#import <assert.h>
typedef struct { int frame; double time; int id,state,a,b; float x,y,vx,vy,size; int c; float tail[10]; } Contact;
_Static_assert(sizeof(Contact)==96,"contact stride");
#import <IOKit/IOKitLib.h>
static NSArray *pads;
static void *owner;

static int (*getLight)(uint32_t,float*),(*setLight)(uint32_t,float);
static CFMachPortRef tap;
static NSTimer *releaseTimer;
static atomic_int epoch;
#import <IOKit/hidsystem/IOLLEvent.h>
#import <ServiceManagement/ServiceManagement.h>
static NSButton *login;
static NSPanel *hud;
#import "Mixer.h"
// Draw both elements from one snapshot. No animated progress indicator.
@interface Meter : NSView
@property int percent;
@property int control;
@end
@implementation Meter
-(void)drawRect:(NSRect)dirty {
 int value=self.percent;
 NSString *name=self.control==1?@"Brightness":self.control==2?(selected.title?:@"Volume"):@"Position";
 NSString *text=value==-3?@"Chrome player unavailable":value==-2?name:value<0?[name stringByAppendingString:@" unavailable"]:
   [NSString stringWithFormat:@"%@     %d%%",name,value];
 NSDictionary *style=@{NSFontAttributeName:[NSFont monospacedDigitSystemFontOfSize:14 weight:NSFontWeightMedium],
                       NSForegroundColorAttributeName:NSColor.whiteColor};
 NSSize size=[text sizeWithAttributes:style];
 [[NSColor colorWithWhite:.08 alpha:self.control==2?.74:.93] setFill];
 [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:19 yRadius:19] fill];
 if(self.control==2){
  drawSources();
  while(size.width>206&&name.length>2){
   name=[name substringToIndex:[name rangeOfComposedCharacterSequenceAtIndex:name.length-1].location];
   text=[NSString stringWithFormat:@"%@…  %@",name,value<0?@"unavailable":[NSString stringWithFormat:@"%d%%",value]];
   size=[text sizeWithAttributes:style];
  }
 }
 [text drawAtPoint:NSMakePoint(round((228-size.width)/2),value<0?24:33) withAttributes:style];
 if(value<0)return;
 NSRect track=NSMakeRect(21,15,186,6);
 [[NSColor colorWithWhite:.29 alpha:1] setFill];
 NSBezierPath *mask=[NSBezierPath bezierPathWithRoundedRect:track xRadius:3 yRadius:3];
 [mask fill];
 if(value==0)return;
 [NSGraphicsContext saveGraphicsState];
 [mask addClip];
 track.size.width*=value/100.0;
 [NSColor.whiteColor setFill];
 NSRectFill(track);
 [NSGraphicsContext restoreGraphicsState];
}
@end
static Meter *meter;
static NSWindow *setup;
static NSTextField *summary,*note;
static NSButton *permissionButton;

static int side;
static float previous,level;
static uint32_t screen;
static AudioDeviceID output;
static const AudioObjectPropertyAddress volume={
 kAudioHardwareServiceDeviceProperty_VirtualMainVolume,kAudioDevicePropertyScopeOutput,0
};
static BOOL readLevel(void){
 if(side==2&&selected!=mac){level=selected.fraction;return [sources containsObject:selected];}
 UInt32 size=sizeof(float);
 if(side==1){
  uint32_t ids[16],n=0;
  screen=CGMainDisplayID();
  CGGetOnlineDisplayList(16,ids,&n);
  for(int i=0;i<n;i++)if(CGDisplayIsBuiltin(ids[i]))screen=ids[i];
  return getLight&&setLight&&!getLight(screen,&level);
 }
 AudioObjectPropertyAddress device={kAudioHardwarePropertyDefaultOutputDevice,kAudioObjectPropertyScopeGlobal,0};
 size=sizeof(output);
 if(AudioObjectGetPropertyData(kAudioObjectSystemObject,&device,0,NULL,&size,&output))return NO;
 size=sizeof(level);
 return output&&!AudioObjectGetPropertyData(output,&volume,0,NULL,&size,&level);
}
static BOOL writeLevel(float v){
 if(side==2&&selected!=mac)return [selected apply:v];
 if(side==1)return !setLight(screen,v);
 return !AudioObjectSetPropertyData(output,&volume,0,NULL,sizeof(v),&v);
}
static void render(void){
 int height=side==2?100:66;
 if(hud.frame.size.height!=height){
  [hud setContentSize:NSMakeSize(228,height)];
  [meter setFrameSize:NSMakeSize(228,height)];
 }
 int percent=level==-3?-3:level==-2?-2:level<0||!isfinite(level)?-1:(int)lroundf(fminf(level,1)*100);
 if(meter.control!=side||meter.percent!=percent){
  meter.control=side;
  meter.percent=percent;
  meter.needsDisplay=YES;
 }
 if(!hud.visible){
  NSRect r=NSScreen.mainScreen.visibleFrame;
  [hud setFrameOrigin:NSMakePoint(NSMidX(r)-114,NSMinY(r)+45)];
  [hud orderFrontRegardless];
 }
}
static double began;static BOOL edgePress;
static BOOL leftCommand(void);
static NSTimer *selectorTimer;
static void cancelSelector(void){
 hudGeneration++;
 [selectorTimer invalidate];selectorTimer=nil;
 hud.alphaValue=1;
}
static void keepSelector(void){
 cancelSelector();
 unsigned token=hudGeneration;
 __block double released=0;
 selectorTimer=[NSTimer timerWithTimeInterval:.03 repeats:YES block:^(NSTimer *timer){
  if(token!=hudGeneration){[timer invalidate];return;}
  if(leftCommand()){released=0;hud.alphaValue=1;return;}
  double now=NSProcessInfo.processInfo.systemUptime;
  if(!released)released=now;
  double fade=(now-released-.8)/.15;
  if(fade>=1){[hud orderOut:nil];cancelSelector();}
  else if(fade>0)hud.alphaValue=1-fade;
 }];
 [NSRunLoop.mainRunLoop addTimer:selectorTimer forMode:NSRunLoopCommonModes];
}
static void showSource(BOOL home){
 scanSources();
 NSUInteger i=[sources indexOfObjectIdenticalTo:selected];
 selected=(home||i==NSNotFound)?mac:sources[(i+1)%sources.count];
 side=2;
 if(selected.nativePlayer)level=-2;else if(!readLevel())level=-1;
 meter.needsDisplay=YES;render();side=0;
 keepSelector();
}
static void checkHold(void){
 if(edgePress&&NSProcessInfo.processInfo.systemUptime-began>=.55){
  edgePress=NO;showSource(YES);side=2;level=-1;
 }
}
static BOOL pendingTap;
static CGPoint origin;
static void toggleSelected(Channel *channel);
static void track(int control){
 if(control==3&&selected!=mac){toggleSelected(selected);return;}
 int command=control==1?5:control==2?4:2;
#ifdef TEST
 extern int lastCommand,commands;
 lastCommand=command;commands++;
#else
 static bool (*sendCommand)(int,CFDictionaryRef);
 static dispatch_once_t once;
 dispatch_once(&once,^{
  void *lib=dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote",RTLD_LAZY);
  if(lib)sendCommand=dlsym(lib,"MRMediaRemoteSendCommand");
 });
 if(sendCommand&&sendCommand(command,NULL))return;
 if(!AXIsProcessTrusted())return;
 int key=control==1?18:control==2?17:16;
 for(int i=0;i<2;i++){
  int state=i?0xb00:0xa00;
  NSEvent *event=[NSEvent otherEventWithType:NSEventTypeSystemDefined location:NSZeroPoint modifierFlags:state timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:0 context:nil subtype:8 data1:(key<<16)|state data2:-1];
  if(event.CGEvent)CGEventPost(kCGSessionEventTap,event.CGEvent);
 }
#endif
}
// Send only to running players, without launching a stopped app.
typedef NSAppleEventDescriptor AE;
static AE *property(OSType code,AE *parent){
 AE *ref=[AE recordDescriptor];
 [ref setDescriptor:[AE descriptorWithTypeCode:'prop'] forKeyword:'want'];
 [ref setDescriptor:[AE descriptorWithEnumCode:'prop'] forKeyword:'form'];
 [ref setDescriptor:[AE descriptorWithTypeCode:code] forKeyword:'seld'];
 [ref setDescriptor:parent?:[AE nullDescriptor] forKeyword:'from'];
 return [ref coerceToDescriptorType:'obj '];
}
static AE *playerEvent(AE *player,AE *ref,AE *value){
 if(!ref)return nil;
 AE *event=[AE appleEventWithEventClass:'core' eventID:value?'setd':'getd' targetDescriptor:player returnID:kAutoGenerateReturnID transactionID:kAnyTransactionID];
 [event setParamDescriptor:ref forKeyword:'----'];
 if(value)[event setParamDescriptor:value forKeyword:'data'];
 AE *reply=[event sendEventWithOptions:NSAppleEventSendWaitForReply timeout:2 error:NULL];
 if(!reply||[reply paramDescriptorForKeyword:'errn'].int32Value)return nil;
 return value?reply:[reply paramDescriptorForKeyword:'----'];
}
#import "Native.h"
#import "Playback.h"
static double targetTime(double length,double fraction){
 return fmin(fmax(0,length-.25),length*fraction);
}
static BOOL scrubbing;
static double basePosition,offset;
static unsigned stroke;
static dispatch_queue_t mediaQueue;
// Read and commit are paired in FIFO order on mediaQueue.
static AE *activePlayer;
static double activeBase,activeLength;
static BOOL activeSpotify;
static double relativeOffset(double dx){
 // Subtract the movement threshold so crossing it never jumps the slider.
 return copysign(fmax(0,fabs(dx)-.025)/.40,dx);
}
static double positionAfterDrag(double base,double delta){
 return fmax(0,fmin(1,base+delta));
}
static void preview(void){
 if(!scrubbing||basePosition<0)return;
 level=positionAfterDrag(basePosition,offset);
 render();
}
static void readPosition(void){
 basePosition=-1;
#ifdef TEST
 extern double simulatedPosition;
 basePosition=simulatedPosition;
#else
 unsigned token=stroke;
 if(!mediaQueue)mediaQueue=dispatch_queue_create("tech.primexa.glide.media",DISPATCH_QUEUE_SERIAL);
 dispatch_async(mediaQueue,^{
  AE *chosen=nil;BOOL spotify=NO;
  for(NSString *bid in @[@"com.spotify.client",@"com.apple.Music"]){
   NSRunningApplication *app=[NSRunningApplication runningApplicationsWithBundleIdentifier:bid].firstObject;
   if(!app||app.terminated)continue;
   AE *player=[AE descriptorWithProcessIdentifier:app.processIdentifier];
   OSType state=playerEvent(player,property('pPlS',nil),nil).enumCodeValue;
   if(state=='kPSP'||(state=='kPSp'&&!chosen)){
    chosen=player;spotify=[bid isEqualToString:@"com.spotify.client"];
    if(state=='kPSP')break;
   }
  }
  double base=-1;
  if(chosen){
   AE *current=property('pTrk',nil);
   double length=current?playerEvent(chosen,property('pDur',current),nil).doubleValue:0;
   if(spotify)length/=1000.;
   activeLength=length;
   AE *position=playerEvent(chosen,property('pPos',nil),nil);
   double seconds=position.doubleValue;
   if(position&&isfinite(seconds)&&isfinite(length)&&length>0&&seconds>=0&&seconds<=length)
    base=seconds/length;
  }
  // Queue confined. A short drag may finish before the read replies.
  activePlayer=chosen;activeBase=base;activeSpotify=spotify;
  dispatch_async(dispatch_get_main_queue(),^{
   if(token!=stroke||!scrubbing)return;
   basePosition=base;
   if(base<0){level=-1;render();}else preview();
  });
 });
#endif
}
static void seek(double delta){
 if(fabs(delta)<.00001)return;
#ifdef TEST
 extern double sought;
 if(basePosition>=0)sought=positionAfterDrag(basePosition,delta);
#else
 double start=NSProcessInfo.processInfo.systemUptime;
 dispatch_async(mediaQueue,^{
  BOOL ok=NO;
  if(activePlayer&&activeBase>=0&&NSProcessInfo.processInfo.systemUptime-start<2){
   double fraction=positionAfterDrag(activeBase,delta);
   if(fraction==activeBase)return;
   AE *current=property('pTrk',nil);
   double length=current?playerEvent(activePlayer,property('pDur',current),nil).doubleValue:0;
   if(activeSpotify)length/=1000.;
   if(length==activeLength&&isfinite(length)&&length>0)
    ok=playerEvent(activePlayer,property('pPos',nil),[AE descriptorWithDouble:targetTime(length,fraction)])!=nil;
  }
  if(!ok)dispatch_async(dispatch_get_main_queue(),^{
   if(owner||hud.visible)return;
   unsigned token=hudGeneration;
   side=3;level=-1;render();side=0;
   dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{if(token==hudGeneration&&!owner)[hud orderOut:nil];});
  });
 });
#endif
}
static void reset(void){BOOL keep=side==2&&hud.visible&&meter.control==2;drag=nil;edgePress=NO;stroke++;scrubbing=NO;pendingTap=NO;[releaseTimer invalidate];releaseTimer=nil;owner=NULL;side=0;if(keep)keepSelector();else [hud orderOut:nil];}
static void stop(void){epoch++;reset();}
static int edge(float x){return x<=.125?1:x>=.875?2:0;}
static float adjusted(int control,float value,float delta){
 return fminf(1,fmaxf(control==1?.02f:0,value+delta*1.35f));
}
// Lock each stroke to its starting device and edge. Only the top centre strip accepts horizontal scrubbing.
static void route(void *dev,int count,CGPoint p){
 if(owner&&owner!=dev)return;
 if(!count){
  if(owner){
   if(edgePress){
    double age=NSProcessInfo.processInfo.systemUptime-began;
    reset();
    showSource(age>=.55);
    return;
   }
   double tapLimit=side==3?.48:.32;
   int action=pendingTap&&NSProcessInfo.processInfo.systemUptime-began<=tapLimit?side:0;
   if(scrubbing)seek(offset);
   reset();
   if(action)track(action);
  }
  return;
 }
 if(count>1){drag.cancel=YES;drag=nil;edgePress=NO;scrubbing=NO;pendingTap=NO;owner=dev;side=0;[hud orderOut:nil];return;}
 if(!owner){
  cancelSelector();owner=dev;side=edge(p.x);previous=p.y;
  if(side!=2||p.y>=.855||meter.control!=2)[hud orderOut:nil];
  if(p.y>=.855&&p.x>=.30&&p.x<=.70)side=3;
  if(!side)return;
  if(side==2&&p.y<.855){
   edgePress=YES;origin=p;began=NSProcessInfo.processInfo.systemUptime;
   return;
  }
  if(p.y>=.855){
   origin=p;began=NSProcessInfo.processInfo.systemUptime;
   pendingTap=YES;return;
  }
  if(!readLevel())level=-1;
  render();return;
 }
 if(side==3){
  if(!scrubbing){
   double dx=fabs(p.x-origin.x),dy=fabs(p.y-origin.y);
   if(fmax(dx,dy)<.025)return;
   pendingTap=NO;
   if(dx<=dy||p.y<.855){side=0;return;}
   scrubbing=YES;readPosition();
  }
  offset=relativeOffset(p.x-origin.x);
  preview();return;
 }
 if(edgePress){
  if(hypot(p.x-origin.x,p.y-origin.y)<.018)return;
  edgePress=NO;
  if(fabs(p.x-origin.x)>fabs(p.y-origin.y)){side=0;return;}
  startVolume();
 }
 if(pendingTap){
  if(hypot(p.x-origin.x,p.y-origin.y)<.025)return;
  pendingTap=NO;
  if(side==2)startVolume();
  else {if(!readLevel())level=-1;render();}
 }
 if(drag){
  drag.delta=(p.y-origin.y)*1.35f;
  pump(drag);return;
 }
 if(!side||level<0)return;
 float delta=p.y-previous;
 if(fabsf(delta)<.004f)return;
 previous=p.y;
 float v=adjusted(side,level,delta);
 if(v==level)return;
 level=writeLevel(v)?v:-1;
 render();
}
// Read only the current modifier state, without monitoring key events.
static BOOL leftCommand(void){
#ifdef TEST
 extern BOOL testHeld;
 return testHeld;
#else
 CGEventFlags flags=CGEventSourceFlagsState(kCGEventSourceStateHIDSystemState);
 return (flags & NX_DEVICELCMDKEYMASK) ||
        ((flags & kCGEventFlagMaskCommand) && CGEventSourceKeyState(kCGEventSourceStateHIDSystemState,55));
#endif
}
static void handleFrame(void *dev,int count,CGPoint p,int token){
 if(token!=epoch)return;
 if(!leftCommand()){if(owner)stop();return;}
 route(dev,count,p);
 if(owner&&!releaseTimer){
  // A resting finger may stop sending frames before Command is released.
  releaseTimer=[NSTimer timerWithTimeInterval:.025 repeats:YES block:^(NSTimer *timer){
   if(!leftCommand())stop();else checkHold();
  }];
  [NSRunLoop.mainRunLoop addTimer:releaseTimer forMode:NSRunLoopCommonModes];
 }
}
static int frame(void *dev,Contact *c,int n,double time,int number){
 int token=epoch;
 if(!leftCommand())return 0;
 int count=0;CGPoint p=CGPointZero;
 for(int i=0;i<n;i++)if(c[i].state==4){count++;p=CGPointMake(c[i].x,c[i].y);}
 if(!isfinite(p.x)||!isfinite(p.y))return 0;
 dispatch_async(dispatch_get_main_queue(),^{handleFrame(dev,count,p,token);});
 return 0;
}
// Optional cursor lock only. The slider path never depends on this tap.
static CGEventRef filter(CGEventTapProxy proxy,CGEventType type,CGEventRef event,void *ref){
 if(type==kCGEventTapDisabledByTimeout||type==kCGEventTapDisabledByUserInput){
  if(tap)CGEventTapEnable(tap,true);
  return event;
 }
 return side&&leftCommand()?NULL:event;
}
static void connectPad(void){
 static void *lib,*ds;
 if(!lib)lib=dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport",RTLD_LAZY);
 if(!ds)ds=dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices",RTLD_LAZY);
 if(ds){getLight=dlsym(ds,"DisplayServicesGetBrightness");setLight=dlsym(ds,"DisplayServicesSetBrightness");}
 if(!lib)return;
 CFArrayRef (*list)(void)=dlsym(lib,"MTDeviceCreateList");
 void (*reg)(void*,typeof(frame)*)=dlsym(lib,"MTRegisterContactFrameCallback");
 void (*unreg)(void*,typeof(frame)*)=dlsym(lib,"MTUnregisterContactFrameCallback");
 int (*begin)(void*,int)=dlsym(lib,"MTDeviceStart");
 void (*end)(void*)=dlsym(lib,"MTDeviceStop");
 int (*family)(void*,int*)=dlsym(lib,"MTDeviceGetFamilyID");
 if(!list||!reg||!unreg||!begin||!end||!family)return;
 stop();
 for(id pad in pads){void *d=(__bridge void*)pad;unreg(d,frame);end(d);}
 pads=nil;
 NSArray *all=CFBridgingRelease(list());
 NSMutableArray *live=[NSMutableArray array];
 for(id pad in all){
  void *d=(__bridge void*)pad;
  int f=0;family(d,&f);
  if(f==0x70||f==0x71)continue; // Magic Mouse
  reg(d,frame);int result=begin(d,0);
  if(result==0)[live addObject:pad]; 
  else {unreg(d,frame);end(d);}
 }
 pads=[live copy];
}
static void check(void){
 if(tap&&!AXIsProcessTrusted()){stop();CFMachPortInvalidate(tap);CFRelease(tap);tap=NULL;}
 if(!tap&&AXIsProcessTrusted()){
  CGEventMask mask=CGEventMaskBit(kCGEventMouseMoved)|CGEventMaskBit(kCGEventLeftMouseDown);
  tap=CGEventTapCreate(kCGSessionEventTap,kCGHeadInsertEventTap,kCGEventTapOptionDefault,mask,filter,NULL);
  if(tap){
   CFRunLoopSourceRef src=CFMachPortCreateRunLoopSource(NULL,tap,0);
   CFRunLoopAddSource(CFRunLoopGetMain(),src,kCFRunLoopCommonModes);CFRelease(src);
  }
 }
 NSString *count=[NSString stringWithFormat:@"%lu trackpad%@",(unsigned long)pads.count,pads.count==1?@"":@"s"];
 summary.stringValue=[NSString stringWithFormat:@"Glide 3.7   ·   %@   ·   %@",count,pads.count?@"Ready":@"Disconnected"];
 SMAppServiceStatus state=SMAppService.mainAppService.status;
 login.state=state==SMAppServiceStatusEnabled?NSControlStateValueOn:NSControlStateValueOff;
 login.title=state==SMAppServiceStatusRequiresApproval?@"Allow Glide in Login Items…":@"Open at login";
 permissionButton.hidden=tap!=NULL;
 note.stringValue=tap?@"Cursor lock is on.":@"Accessibility enables cursor lock and player buttons.";
}
static IONotificationPortRef port;
static io_iterator_t added,removed;
static dispatch_block_t pending;
static BOOL drain(io_iterator_t it){
 io_object_t obj;BOOL found=NO;
 while((obj=IOIteratorNext(it))){IOObjectRelease(obj);found=YES;}
 return found;
}
static void refresh(void){
 if(pending)dispatch_block_cancel(pending);
 pending=dispatch_block_create(0,^{pending=nil;connectPad();check();});
 dispatch_after(dispatch_time(DISPATCH_TIME_NOW,400*NSEC_PER_MSEC),dispatch_get_main_queue(),pending);
}
static void changed(void *ctx,io_iterator_t it){if(drain(it))refresh();}
static void observe(void){
 port=IONotificationPortCreate(kIOMainPortDefault);
 if(!port)return;
 IONotificationPortSetDispatchQueue(port,dispatch_get_main_queue());
 if(!IOServiceAddMatchingNotification(port,kIOFirstMatchNotification,IOServiceMatching("AppleMultitouchDevice"),changed,NULL,&added))drain(added);
 if(!IOServiceAddMatchingNotification(port,kIOTerminatedNotification,IOServiceMatching("AppleMultitouchDevice"),changed,NULL,&removed))drain(removed);
 [NSWorkspace.sharedWorkspace.notificationCenter addObserverForName:NSWorkspaceDidWakeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){refresh();}];
}
@interface Glide:NSObject<NSApplicationDelegate> @end
@implementation Glide
-(void)show{
 check();[NSApp activateIgnoringOtherApps:YES];[setup makeKeyAndOrderFront:nil];
}
-(void)applicationDidBecomeActive:(NSNotification*)note{check();}
-(void)toggleLogin:(NSButton*)sender{
 SMAppService *service=SMAppService.mainAppService;
 if(service.status==SMAppServiceStatusRequiresApproval){
  [SMAppService openSystemSettingsLoginItems];check();return;
 }
 NSError *err=nil;
 BOOL ok=sender.state==NSControlStateValueOn?[service registerAndReturnError:&err]:[service unregisterAndReturnError:&err];
 check();
 if(!ok&&err)[[NSAlert alertWithError:err] runModal];
}
-(BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication*)app{return NO;}
-(BOOL)applicationShouldHandleReopen:(NSApplication*)app hasVisibleWindows:(BOOL)visible{[self show];return YES;}
-(void)allow{

 [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"]];
}
-(void)applicationWillTerminate:(NSNotification*)n{for(Channel *c in channels.allValues)[c disconnect];}
-(void)applicationDidFinishLaunching:(NSNotification*)n{
 initMixer();
 [NSTimer scheduledTimerWithTimeInterval:2 repeats:YES block:^(NSTimer *t){
  if(owner)return;
  for(NSString *key in channels.allKeys){
   Channel *c=channels[key];
   if(!c.healthy||![NSRunningApplication runningApplicationsWithBundleIdentifier:key].count){
    [c disconnect];[channels removeObjectForKey:key];
   }
  }
 }];
 hud=[[NSPanel alloc]initWithContentRect:NSMakeRect(0,0,228,66) styleMask:NSWindowStyleMaskBorderless|NSWindowStyleMaskNonactivatingPanel backing:NSBackingStoreBuffered defer:NO];
 hud.level=NSStatusWindowLevel;hud.opaque=NO;hud.backgroundColor=NSColor.clearColor;
 hud.ignoresMouseEvents=YES;hud.hidesOnDeactivate=NO;
 hud.collectionBehavior=NSWindowCollectionBehaviorCanJoinAllSpaces|NSWindowCollectionBehaviorFullScreenAuxiliary;
 hud.animationBehavior=NSWindowAnimationBehaviorNone;
 meter=[[Meter alloc]initWithFrame:NSMakeRect(0,0,228,66)];
 hud.contentView=meter;
 hud.appearance=[NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
 setup=[[NSWindow alloc]initWithContentRect:NSMakeRect(0,0,420,404) styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable backing:NSBackingStoreBuffered defer:NO];
 setup.title=@"Glide";setup.releasedWhenClosed=NO;[setup center];
 summary=[NSTextField labelWithString:@""];summary.frame=NSMakeRect(22,357,380,24);
 summary.font=[NSFont systemFontOfSize:14 weight:NSFontWeightSemibold];[setup.contentView addSubview:summary];
 NSTextField *help=[NSTextField wrappingLabelWithString:@"Hold left ⌘ and use one finger.\n\nSlide left edge         Brightness\nSlide right edge      Adjust selected volume\nTap right edge        Switch audio source\nHold right edge      Return to Mac volume\nTap top left               Previous track\nTap top right             Next track\nTap top centre         Play / pause selected source\nSlide top centre      Seek in Spotify or Music"];
 help.frame=NSMakeRect(22,125,380,220);help.font=[NSFont systemFontOfSize:15];[setup.contentView addSubview:help];
 note=[NSTextField labelWithString:@""];note.frame=NSMakeRect(22,63,380,22);note.textColor=NSColor.secondaryLabelColor;[setup.contentView addSubview:note];
 permissionButton=[NSButton buttonWithTitle:@"Cursor lock (optional)…" target:self action:@selector(allow)];
 permissionButton.frame=NSMakeRect(15,20,190,32);[setup.contentView addSubview:permissionButton];
 login=[NSButton checkboxWithTitle:@"Open at login" target:self action:@selector(toggleLogin:)];
 login.frame=NSMakeRect(20,98,350,26);[setup.contentView addSubview:login];
 NSButton *quit=[NSButton buttonWithTitle:@"Quit Glide" target:NSApp action:@selector(terminate:)];
 quit.frame=NSMakeRect(205,20,108,32);[setup.contentView addSubview:quit];
 NSButton *done=[NSButton buttonWithTitle:@"Done" target:setup action:@selector(performClose:)];
 done.frame=NSMakeRect(315,20,88,32);done.keyEquivalent=@"\r";[setup.contentView addSubview:done];
 observe();connectPad();check();if(SMAppService.mainAppService.status!=SMAppServiceStatusEnabled)[self show];
}
@end
#ifndef TEST
int main(void){@autoreleasepool{
 [NSApplication sharedApplication];Glide *g=[Glide new];NSApp.delegate=g;[NSApp run];return 0;
}}
#endif
