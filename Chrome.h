// Address Chrome's own media session. Never retry a toggle via a global media
// key or a page button, even on timeout: the first command may have arrived.
typedef void (^GlideReply)(int,CFArrayRef);
typedef Boolean (*GlideAppCommand)(int,CFDictionaryRef,CFTypeRef,CFStringRef,unsigned,dispatch_queue_t,GlideReply);
static BOOL chromeToggle(GlideAppCommand send,CFTypeRef origin){
 if(!send||!origin)return NO;
 dispatch_semaphore_t done=dispatch_semaphore_create(0);
 __block BOOL success=NO;
 Boolean queued=send(2,NULL,origin,CFSTR("com.google.Chrome"),0,
   dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^(int error,CFArrayRef statuses){
    success=error==0;
    for(NSNumber *status in (__bridge NSArray *)statuses)
     if(![status isKindOfClass:NSNumber.class]||status.integerValue!=0)success=NO;
#ifdef GLIDE_QA
    NSLog(@"Chrome reply %d %@",error,(__bridge NSArray *)statuses);
#endif
    dispatch_semaphore_signal(done);
   });
 return queued&&dispatch_semaphore_wait(done,dispatch_time(DISPATCH_TIME_NOW,1200*NSEC_PER_MSEC))==0&&success;
}
static BOOL chromeSession(void){
 static GlideAppCommand send;
 static CFTypeRef (*local)(void);
 static dispatch_once_t once;
 dispatch_once(&once,^{
  void *lib=dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote",RTLD_LAZY);
  if(lib){
   send=dlsym(lib,"MRMediaRemoteSendCommandToApp");
   local=dlsym(lib,"MRMediaRemoteGetLocalOrigin");
  }
 });
 return chromeToggle(send,local?local():NULL);
}
