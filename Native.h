// Each drag owns its player and base volume. Coalesce frames while the player replies.
@interface NativeDrag:NSObject
@property(strong) Channel *channel;
@property(strong) NSRunningApplication *app;
@property float delta;
@property int last,base;
@property BOOL busy,ready,cancel;
@property double started;
@end
@implementation NativeDrag
@end
static NativeDrag *drag;
static dispatch_queue_t playerQueue;
static void pump(NativeDrag *d){
 if(d.busy||d.cancel)return;
 int target=d.ready?MAX(0,MIN(100,d.base+(int)lroundf(d.delta*100))):-1;
 if(d.ready){
  d.channel.fraction=target/100.f;
  if(drag==d){level=d.channel.fraction;render();}
  if(target==d.last)return;
 }
 d.busy=YES;
 if(!playerQueue)playerQueue=dispatch_queue_create("tech.primexa.glide.players",DISPATCH_QUEUE_SERIAL);
 dispatch_async(playerQueue,^{
  AE *player=d.app&&!d.app.terminated?[AE descriptorWithProcessIdentifier:d.app.processIdentifier]:nil;
  AE *result=player&&!d.cancel?playerEvent(player,property('pVol',nil),target<0?nil:[AE descriptorWithInt32:target]):nil;
  dispatch_async(dispatch_get_main_queue(),^{
   d.busy=NO;
   if(d.cancel)return;
   if(!result||(target<0&&NSProcessInfo.processInfo.systemUptime-d.started>2)){
    d.cancel=YES;
    if(drag==d){level=-1;render();}
    return;
   }
   if(target<0){d.base=d.last=result.int32Value;d.ready=YES;}
   else d.last=target;
   pump(d);
  });
 });
}
static void startVolume(void){
 scanSources();meter.needsDisplay=YES;
 if(![sources containsObject:selected]){level=-1;render();return;}
 if(selected.nativePlayer){
  drag=[NativeDrag new];drag.channel=selected;
  drag.app=[NSRunningApplication runningApplicationsWithBundleIdentifier:selected.key].firstObject;
  drag.started=NSProcessInfo.processInfo.systemUptime;
  level=-2;render();pump(drag);return;
 }
 if(!readLevel())level=-1;
 render();
}
