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
// Draw both elements from one snapshot. No animated progress indicator.
@interface Meter : NSView
@property int percent;
@property int control;
@end
@implementation Meter
-(void)drawRect:(NSRect)dirty {
 int value=self.percent;
 NSString *name=self.control==1?@"Brightness":@"Volume";
 NSString *text=value<0?[name stringByAppendingString:@" unavailable"]:
   [NSString stringWithFormat:@"%@     %d%%",name,value];
 NSDictionary *style=@{NSFontAttributeName:[NSFont monospacedDigitSystemFontOfSize:14 weight:NSFontWeightMedium],
                       NSForegroundColorAttributeName:NSColor.whiteColor};
 NSSize size=[text sizeWithAttributes:style];
 [[NSColor colorWithWhite:.08 alpha:.93] setFill];
 [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:19 yRadius:19] fill];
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
 if(side==1)return !setLight(screen,v);
 return !AudioObjectSetPropertyData(output,&volume,0,NULL,sizeof(v),&v);
}
static void render(void){
 int percent=level<0||!isfinite(level)?-1:(int)lroundf(fminf(level,1)*100);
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
static void reset(void){[releaseTimer invalidate];releaseTimer=nil;owner=NULL;side=0;[hud orderOut:nil];}
static void stop(void){epoch++;reset();}
static int edge(float x){return x<=.125?1:x>=.875?2:0;}
static float adjusted(int control,float value,float delta){
 return fminf(1,fmaxf(control==1?.02f:0,value+delta*1.35f));
}
// Lock each stroke to its starting device and edge. Ignore center starts.
static void route(void *dev,int count,CGPoint p){
 if(owner&&owner!=dev)return;
 if(!count){if(owner)reset();return;}
 if(count>1){owner=dev;side=0;[hud orderOut:nil];return;}
 if(!owner){
  owner=dev;side=edge(p.x);previous=p.y;
  if(!side)return;
  if(!readLevel())level=-1;
  render();return;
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
static BOOL rightCommand(void){
#ifdef TEST
 extern BOOL testHeld;
 return testHeld;
#else
 CGEventFlags flags=CGEventSourceFlagsState(kCGEventSourceStateHIDSystemState);
 return (flags & NX_DEVICERCMDKEYMASK) ||
        ((flags & kCGEventFlagMaskCommand) && CGEventSourceKeyState(kCGEventSourceStateHIDSystemState,54));
#endif
}
static void handleFrame(void *dev,int count,CGPoint p,int token){
 if(token!=epoch)return;
 if(!rightCommand()){if(owner)stop();return;}
 route(dev,count,p);
 if(owner&&!releaseTimer){
  // A resting finger may stop sending frames before Command is released.
  releaseTimer=[NSTimer timerWithTimeInterval:.025 repeats:YES block:^(NSTimer *timer){
   if(!rightCommand())stop();
  }];
  [NSRunLoop.mainRunLoop addTimer:releaseTimer forMode:NSRunLoopCommonModes];
 }
}
static int frame(void *dev,Contact *c,int n,double time,int number){
 int token=epoch;
 if(!rightCommand())return 0;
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
 return side&&rightCommand()?NULL:event;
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
 summary.stringValue=[NSString stringWithFormat:@"Glide 3.3   ·   %@   ·   %@",count,pads.count?@"Ready":@"Disconnected"];
 SMAppServiceStatus state=SMAppService.mainAppService.status;
 login.state=state==SMAppServiceStatusEnabled?NSControlStateValueOn:NSControlStateValueOff;
 login.title=state==SMAppServiceStatusRequiresApproval?@"Allow Glide in Login Items…":@"Open at login";
 permissionButton.hidden=tap!=NULL;
 note.stringValue=tap?@"Cursor lock is on.":@"Only cursor lock needs Accessibility access.";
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
-(void)applicationDidFinishLaunching:(NSNotification*)n{
 hud=[[NSPanel alloc]initWithContentRect:NSMakeRect(0,0,228,66) styleMask:NSWindowStyleMaskBorderless|NSWindowStyleMaskNonactivatingPanel backing:NSBackingStoreBuffered defer:NO];
 hud.level=NSStatusWindowLevel;hud.opaque=NO;hud.backgroundColor=NSColor.clearColor;
 hud.ignoresMouseEvents=YES;hud.hidesOnDeactivate=NO;
 hud.collectionBehavior=NSWindowCollectionBehaviorCanJoinAllSpaces|NSWindowCollectionBehaviorFullScreenAuxiliary;
 hud.animationBehavior=NSWindowAnimationBehaviorNone;
 meter=[[Meter alloc]initWithFrame:NSMakeRect(0,0,228,66)];
 hud.contentView=meter;
 setup=[[NSWindow alloc]initWithContentRect:NSMakeRect(0,0,420,266) styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable backing:NSBackingStoreBuffered defer:NO];
 setup.title=@"Glide";setup.releasedWhenClosed=NO;[setup center];
 summary=[NSTextField labelWithString:@""];summary.frame=NSMakeRect(22,219,380,24);
 summary.font=[NSFont systemFontOfSize:14 weight:NSFontWeightSemibold];[setup.contentView addSubview:summary];
 NSTextField *help=[NSTextField wrappingLabelWithString:@"Hold right ⌘ and slide one finger up or down.\n\nLeft edge          Brightness\nRight edge       Volume"];
 help.frame=NSMakeRect(22,125,380,82);help.font=[NSFont systemFontOfSize:15];[setup.contentView addSubview:help];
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
