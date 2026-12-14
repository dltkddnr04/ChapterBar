#include "../src/request_state.h"
#include <assert.h>
#include <stdio.h>
int main(void){
    CBRequestState s=CB_REQ_IDLE;
    s=cb_request_transition(s,CB_BEGIN_POLL);assert(cb_request_polling(s)&&!cb_request_busy(s));
    s=cb_request_transition(s,CB_BEGIN_COMMAND);assert(cb_request_polling(s)&&cb_request_busy(s));
    s=cb_request_transition(s,CB_END_POLL);assert(!cb_request_polling(s)&&cb_request_busy(s));
    s=cb_request_transition(s,CB_END_COMMAND);assert(s==CB_REQ_IDLE);
    for(unsigned mask=0;mask<65536;mask++){s=CB_REQ_IDLE;for(unsigned j=0;j<8;j++){s=cb_request_transition(s,(CBRequestEvent)((mask>>(2*j))&3));assert(s<=CB_REQ_POLL_THEN_COMMAND);assert((cb_request_polling(s)||cb_request_busy(s))==(s!=CB_REQ_IDLE));}}
    for(unsigned mask=0;mask<6561;mask++){unsigned x=mask;CBTargetState t=CB_TARGET_ABSENT;for(unsigned j=0;j<8;j++){unsigned e=x%3;x/=3;t=cb_target_transition(t,(CBTargetEvent)e);assert(t<=CB_TARGET_VERIFIED);assert((t==CB_TARGET_VERIFIED)==(e==CB_TARGET_ACCEPT));}}
    puts("PASS: 65536 request and 6561 target transition sequences");return 0;
}
