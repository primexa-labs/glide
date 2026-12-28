#import <CoreAudio/AudioHardwareTapping.h>
#import <CoreAudio/CATapDescription.h>
static BOOL fetchAudio(AudioObjectID idn,UInt32 key,void *v,UInt32 n){
 AudioObjectPropertyAddress p={key,kAudioObjectPropertyScopeGlobal,0};
 return idn&&AudioObjectGetPropertyData(idn,&p,0,NULL,&n,v)==0;
}
static NSArray<NSNumber*> *audioIDs(UInt32 obj,UInt32 key,UInt32 scope){
 AudioObjectPropertyAddress p={key,scope,0};
 UInt32 n=0;
 if(AudioObjectGetPropertyDataSize(obj,&p,0,NULL,&n)||!n)return @[];
 NSMutableData *mem=[NSMutableData dataWithLength:n];
 UInt32 *a=mem.mutableBytes;
 if(AudioObjectGetPropertyData(obj,&p,0,NULL,&n,a))return @[];
 NSMutableArray *result=[NSMutableArray array];
 for(int i=0;i<n/4;i++)[result addObject:@(a[i])];
 return result;
}
static AudioDeviceID defaultDevice(void){
 AudioDeviceID device=0;
 fetchAudio(kAudioObjectSystemObject,kAudioHardwarePropertyDefaultOutputDevice,&device,sizeof(device));
 return device;
}
// No allocations, locks, file access or Objective-C calls on the audio thread.
typedef struct { _Atomic(float) target; float current; atomic_bool badFormat; } Gain;
static OSStatus mixIO(AudioDeviceID device,const AudioTimeStamp *now,const AudioBufferList *input,const AudioTimeStamp *t,AudioBufferList *out,const AudioTimeStamp *when,void *ctx){
 Gain *g=ctx;
 if(!input||!out||!input->mNumberBuffers||!out->mNumberBuffers)return 0;
 const AudioBuffer *src=&input->mBuffers[input->mNumberBuffers-1];
 AudioBuffer *dst=&out->mBuffers[0];
 if(!src->mData||!dst->mData)return 0;
 if(src->mNumberChannels!=2||dst->mNumberChannels!=2||src->mDataByteSize!=dst->mDataByteSize){
  atomic_store(&g->badFormat,true);return 0;
 }
 float target=atomic_load_explicit(&g->target,memory_order_relaxed);
 const float *in=src->mData;float *buf=dst->mData;
 for(unsigned i=0;i+1<src->mDataByteSize/sizeof(float);i+=2){
  float step=target-g->current;
  g->current=fabsf(step)<.00001f?target:g->current+.008f*step;
  buf[i]=in[i]*g->current;buf[i+1]=in[i+1]*g->current;
 }
 return 0;
}
@interface Channel:NSObject {
 @public Gain gain;
 AudioObjectID processTap,bus,device;
 AudioDeviceIOProcID proc;
}
@property(copy) NSString *key,*title;
@property(strong) NSImage *icon;
@property(copy) NSArray<NSNumber*> *ids;
@property float fraction;
@property BOOL nativePlayer;
-(BOOL)apply:(float)v;
-(void)disconnect;
-(BOOL)healthy;
@end
@implementation Channel
-(BOOL)healthy{return !bus||(device==defaultDevice()&&!atomic_load(&gain.badFormat));}
-(void)disconnect{
 if(proc){AudioDeviceStop(bus,proc);AudioDeviceDestroyIOProcID(bus,proc);proc=NULL;}
 if(bus){AudioHardwareDestroyAggregateDevice(bus);bus=0;}
 if(@available(macOS 14.2,*)){
  if(processTap){AudioHardwareDestroyProcessTap(processTap);processTap=0;}
 }
 _fraction=1;
}
-(BOOL)install:(float)v API_AVAILABLE(macos(14.2)){
 device=defaultDevice();
 if(!device||!_ids.count)return NO;
 NSArray *streams=audioIDs(device,kAudioDevicePropertyStreams,kAudioDevicePropertyScopeOutput);
 AudioStreamBasicDescription format={0};
 if(!fetchAudio([streams.firstObject unsignedIntValue],kAudioStreamPropertyVirtualFormat,&format,sizeof(format))||
 format.mChannelsPerFrame!=2||format.mBytesPerFrame!=8||!(format.mFormatFlags&kAudioFormatFlagIsFloat))return NO;
 CFStringRef str=NULL;
 if(!fetchAudio(device,kAudioDevicePropertyDeviceUID,&str,sizeof(str))||!str)return NO;
 NSString *uid=CFBridgingRelease(str);
 CATapDescription *desc=[[CATapDescription alloc]initWithProcesses:_ids andDeviceUID:uid withStream:0];
 desc.name=@"Glide";desc.privateTap=YES;desc.muteBehavior=CATapMutedWhenTapped;
 if(AudioHardwareCreateProcessTap(desc,&processTap)||!processTap)return NO;
 AudioStreamBasicDescription f={0};
 if(!fetchAudio(processTap,kAudioTapPropertyFormat,&f,sizeof(f))||f.mChannelsPerFrame!=2||
    f.mBytesPerFrame!=8||!(f.mFormatFlags&kAudioFormatFlagIsFloat)||f.mSampleRate!=format.mSampleRate)return NO;
 NSDictionary *cfg=@{@kAudioAggregateDeviceNameKey:@"Glide",
 @kAudioAggregateDeviceUIDKey:NSUUID.UUID.UUIDString,@kAudioAggregateDeviceIsPrivateKey:@YES,
 @kAudioAggregateDeviceMainSubDeviceKey:uid,
 @kAudioAggregateDeviceSubDeviceListKey:@[@{@kAudioSubDeviceUIDKey:uid,@kAudioSubDeviceInputChannelsKey:@0}],
 @kAudioAggregateDeviceTapListKey:@[@{@kAudioSubTapUIDKey:desc.UUID.UUIDString,@kAudioSubTapDriftCompensationKey:@YES}],
 @kAudioAggregateDeviceTapAutoStartKey:@YES};
 if(AudioHardwareCreateAggregateDevice((__bridge CFDictionaryRef)cfg,&bus)||!bus)return NO;
 atomic_store(&gain.target,v);gain.current=v;atomic_store(&gain.badFormat,false);
 if(AudioDeviceCreateIOProcID(bus,mixIO,&gain,&proc))return NO;
 return AudioDeviceStart(bus,proc)==0;
}
-(BOOL)apply:(float)v{
#ifdef TEST
 _fraction=v;return YES;
#else
 if(v>=1){[self disconnect];return YES;}
 if(bus&&self.healthy){atomic_store(&gain.target,v);_fraction=v;return YES;}
 [self disconnect];
 if(@available(macOS 14.2,*)){
  if([self install:v]){_fraction=v;return YES;}
 }
 [self disconnect];return NO;
#endif
}
@end
static Channel *mac,*selected;
static NSArray<Channel*> *sources;
static NSMutableDictionary<NSString*,Channel*> *channels;
static unsigned hudGeneration;
static void initMixer(void){
 mac=[Channel new];mac.key=@"";mac.title=@"Mac";mac.fraction=1;
 mac.icon=[NSImage imageWithSystemSymbolName:@"laptopcomputer" accessibilityDescription:@"Mac"];
 selected=mac;sources=@[mac];channels=[NSMutableDictionary dictionary];
}
static void scanSources(void){
#ifndef TEST
 if(@available(macOS 14.2,*)){
  NSMutableDictionary *groups=[NSMutableDictionary dictionary];
  NSMutableDictionary *apps=[NSMutableDictionary dictionary];
  NSArray *running=NSWorkspace.sharedWorkspace.runningApplications;
  for(NSRunningApplication *app in running)
   if(app.activationPolicy==NSApplicationActivationPolicyRegular&&app.bundleIdentifier)apps[app.bundleIdentifier]=app;
  for(NSNumber *num in audioIDs(kAudioObjectSystemObject,kAudioHardwarePropertyProcessObjectList,kAudioObjectPropertyScopeGlobal)){
   UInt32 obj=num.unsignedIntValue,playing=0;pid_t pid=0;
   if(!fetchAudio(obj,kAudioProcessPropertyIsRunningOutput,&playing,4)||!playing||
      !fetchAudio(obj,kAudioProcessPropertyPID,&pid,4)||pid<=0||pid==getpid())continue;
   NSRunningApplication *app=[NSRunningApplication runningApplicationWithProcessIdentifier:pid];
   NSString *key=app.bundleIdentifier;
   if(!key.length){
    CFStringRef b=NULL;
    if(fetchAudio(obj,kAudioProcessPropertyBundleID,&b,sizeof(b))&&b)key=CFBridgingRelease(b);
   }
   if(!key.length)continue;
   if(!apps[key]){
    for(NSString *bid in apps){
     NSRunningApplication *parent=apps[bid];
     if([key hasPrefix:[bid stringByAppendingString:@"."]]||
       (parent.bundleURL.path.length&&[app.executableURL.path hasPrefix:[parent.bundleURL.path stringByAppendingString:@"/"]])){
      key=bid;break;
     }
    }
   }
   if(!apps[key])continue;
   if(!groups[key])groups[key]=[NSMutableArray array];
   [groups[key] addObject:num];
  }
  // Keep a paused player selectable while its app remains open.
  for(NSString *key in channels)
   if(apps[key]&&!groups[key]&&(channels[key].nativePlayer||channels[key]==selected))
    groups[key]=channels[key].ids?:@[];
  NSMutableArray *list=[NSMutableArray arrayWithObject:mac];
  for(NSString *key in [groups.allKeys sortedArrayUsingSelector:@selector(compare:)]){
   NSRunningApplication *app=apps[key];Channel *c=channels[key];
   if(!c){c=[Channel new];c.key=key;c.nativePlayer=[key isEqual:@"com.spotify.client"]||[key isEqual:@"com.apple.Music"];c.title=app.localizedName?:key;c.icon=app.icon;c.fraction=1;channels[key]=c;}
   NSArray *ids=[groups[key] sortedArrayUsingSelector:@selector(compare:)];
   if(![c.ids isEqual:ids]||!c.healthy){
    float v=c.fraction;[c disconnect];c.ids=ids;
    if(v<1&&!c.nativePlayer)[c apply:v];
   }
   [list addObject:c];
  }
  for(NSString *key in channels.allKeys)if(!apps[key]||![channels[key] healthy]){
   [channels[key] disconnect];[channels removeObjectForKey:key];
  }
  sources=list;
  if(selected!=mac&&![sources containsObject:selected]&&channels[selected.key]&&groups[selected.key])selected=channels[selected.key];
 }
#endif
}
static void drawSources(void){
 NSUInteger index=[sources indexOfObjectIdenticalTo:selected],count=MIN(6,sources.count);
 if(index==NSNotFound||!count)return;
 NSInteger start=MIN((NSInteger)sources.count-(NSInteger)count,MAX(0,(NSInteger)index-2));
 for(int i=0;i<count;i++){
  Channel *c=sources[start+i];BOOL active=c==selected;
  NSRect rect=NSMakeRect(114-count*16+i*32+2,63,28,28);
  if(active){
   NSBezierPath *p=[NSBezierPath bezierPathWithRoundedRect:rect xRadius:9 yRadius:9];
   [[NSColor colorWithWhite:1 alpha:.18] setFill];[p fill];
   [[NSColor colorWithWhite:1 alpha:.48] setStroke];p.lineWidth=.7;[p stroke];
  }
  NSRect icon=NSInsetRect(rect,4,4);
  if(c==mac)icon=NSInsetRect(icon,0,2);
  [c.icon drawInRect:icon fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:active?1:.63];
 }
}
