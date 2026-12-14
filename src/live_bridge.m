#import "live_bridge.h"
#import <Network/Network.h>
@interface CBLiveBridge ()
@property(nonatomic) uint16_t port;
@property(nonatomic,copy) NSString *token;
@property(nonatomic,strong) nw_listener_t listener;
@property(nonatomic,strong) nw_connection_t peer;
@property(nonatomic,strong) NSMutableSet *candidates;
@property(nonatomic,strong) NSMutableArray<NSDictionary *> *outbox;
@property(nonatomic) BOOL sending;
@end
@implementation CBLiveBridge
- (BOOL)connected{return self.peer!=nil;}
- (void)start{
    if(self.listener)return;
    self.token=[NSString stringWithFormat:@"%@%@",NSUUID.UUID.UUIDString,NSUUID.UUID.UUIDString];
    self.candidates=[NSMutableSet set];self.outbox=[NSMutableArray array];
    nw_parameters_t params=nw_parameters_create_secure_tcp(NW_PARAMETERS_DISABLE_PROTOCOL,NW_PARAMETERS_DEFAULT_CONFIGURATION);
    nw_parameters_set_local_endpoint(params,nw_endpoint_create_host("127.0.0.1","0"));
    nw_protocol_options_t ws=nw_ws_create_options(nw_ws_version_13);
    nw_ws_options_set_auto_reply_ping(ws,true);
    nw_ws_options_set_maximum_message_size(ws,2*1024*1024);
    nw_protocol_stack_prepend_application_protocol(nw_parameters_copy_default_protocol_stack(params),ws);
    self.listener=nw_listener_create(params);
    if(!self.listener)return;
    __weak typeof(self) weak=self;
    nw_listener_set_queue(self.listener,dispatch_get_main_queue());
    nw_listener_set_state_changed_handler(self.listener,^(nw_listener_state_t state,nw_error_t error){
        CBLiveBridge *s=weak;if(!s)return;
        if(state==nw_listener_state_ready)s.port=nw_listener_get_port(s.listener);
        if(state==nw_listener_state_failed||state==nw_listener_state_cancelled)s.port=0;
    });
    nw_listener_set_new_connection_handler(self.listener,^(nw_connection_t c){
        CBLiveBridge *s=weak;if(!s||s.candidates.count>=4){nw_connection_cancel(c);return;}
        // The listener is IPv4 loopback only; never expose a LAN endpoint.
        [s.candidates addObject:c];nw_connection_set_queue(c,dispatch_get_main_queue());
        nw_connection_set_state_changed_handler(c,^(nw_connection_state_t state,nw_error_t error){
            CBLiveBridge *b=weak;if(!b)return;
            if(state==nw_connection_state_ready)[b receive:c];
            else if(state==nw_connection_state_failed||state==nw_connection_state_cancelled)[b drop:c];
        });
        nw_connection_start(c);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,2*NSEC_PER_SEC),dispatch_get_main_queue(),^{
            CBLiveBridge *b=weak;if(b&&[b.candidates containsObject:c]&&b.peer!=c)[b drop:c];
        });
    });
    nw_listener_start(self.listener);
}
- (void)drop:(nw_connection_t)c{
    if(!c)return;
    [self.candidates removeObject:c];
    BOOL wasPeer=self.peer==c;
    if(wasPeer){self.peer=nil;self.sending=NO;[self.outbox removeAllObjects];}
    nw_connection_set_state_changed_handler(c,NULL);nw_connection_cancel(c);
    if(wasPeer&&self.onDisconnect)self.onDisconnect();
}
- (void)receive:(nw_connection_t)c{
    __weak typeof(self) weak=self;
    nw_connection_receive_message(c,^(dispatch_data_t bytes,nw_content_context_t context,bool complete,nw_error_t error){
        CBLiveBridge *s=weak;if(!s||![s.candidates containsObject:c])return;
        if(error||!bytes||dispatch_data_get_size(bytes)>2*1024*1024){[s drop:c];return;}
        NSMutableData *data=[NSMutableData data];
        dispatch_data_apply(bytes,^bool(dispatch_data_t region,size_t offset,const void *buffer,size_t size){[data appendBytes:buffer length:size];return true;});
        id message=[NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        if(![message isKindOfClass:NSDictionary.class]){[s drop:c];return;}
        if(s.peer!=c){
            if(s.peer||![message[@"type"] isEqual:@"hello"]||![message[@"token"] isEqual:s.token]||![message[@"protocol"] isEqual:@2]){[s drop:c];return;}
            s.peer=c;
            [s send:@{@"type":@"ready",@"protocol":@2}];
        }else if(s.onMessage)s.onMessage(message);
        if([s.candidates containsObject:c])[s receive:c];
    });
}
- (BOOL)send:(NSDictionary *)message{
    if(!self.peer)return NO;
    BOOL preview=[message[@"op"] isEqual:@"scrubPreview"];
    // One unsent preview per gesture. Preserve control-message ordering.
    if(preview||[message[@"op"] isEqual:@"scrubEnd"]||[message[@"op"] isEqual:@"scrubCancel"]){
        NSIndexSet *old=[self.outbox indexesOfObjectsPassingTest:^BOOL(NSDictionary *x,NSUInteger i,BOOL *stop){
            return [x[@"op"] isEqual:@"scrubPreview"]&&[x[@"gesture"] isEqual:message[@"gesture"]];
        }];[self.outbox removeObjectsAtIndexes:old];
    }
    if(self.outbox.count>=32){[self drop:self.peer];return NO;}
    [self.outbox addObject:message];[self flush];return YES;
}
- (void)flush{
    if(self.sending||!self.peer||!self.outbox.count)return;
    NSDictionary *message=self.outbox.firstObject;[self.outbox removeObjectAtIndex:0];
    NSData *data=[NSJSONSerialization dataWithJSONObject:message options:0 error:nil];if(!data){[self drop:self.peer];return;}
    nw_connection_t c=self.peer;
    dispatch_data_t bytes=dispatch_data_create(data.bytes,data.length,dispatch_get_main_queue(),^{(void)data;});
    nw_content_context_t context=nw_content_context_create("chapterbar.json");
    nw_content_context_set_metadata_for_protocol(context,nw_ws_create_metadata(nw_ws_opcode_text));
    self.sending=YES;__weak typeof(self) weak=self;
    nw_connection_send(c,bytes,context,true,^(nw_error_t error){
        CBLiveBridge *s=weak;if(!s||s.peer!=c)return;
        s.sending=NO;if(error)[s drop:c];else [s flush];
    });
}
- (void)stop{
    for(nw_connection_t c in self.candidates.allObjects)[self drop:c];
    if(self.listener){nw_listener_cancel(self.listener);self.listener=nil;}self.port=0;self.token=nil;
}
@end
