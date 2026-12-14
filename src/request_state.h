#ifndef CB_REQUEST_STATE_H
#define CB_REQUEST_STATE_H
#include <stdbool.h>
typedef enum { CB_REQ_IDLE,CB_REQ_POLL,CB_REQ_COMMAND,CB_REQ_POLL_THEN_COMMAND } CBRequestState;
typedef enum { CB_BEGIN_POLL,CB_END_POLL,CB_BEGIN_COMMAND,CB_END_COMMAND } CBRequestEvent;
static inline CBRequestState cb_request_transition(CBRequestState s,CBRequestEvent e){
    switch(e){
        case CB_BEGIN_POLL:return s==CB_REQ_IDLE?CB_REQ_POLL:s;
        case CB_END_POLL:return s==CB_REQ_POLL?CB_REQ_IDLE:s==CB_REQ_POLL_THEN_COMMAND?CB_REQ_COMMAND:s;
        case CB_BEGIN_COMMAND:return s==CB_REQ_IDLE?CB_REQ_COMMAND:s==CB_REQ_POLL?CB_REQ_POLL_THEN_COMMAND:s;
        case CB_END_COMMAND:return s==CB_REQ_COMMAND?CB_REQ_IDLE:s==CB_REQ_POLL_THEN_COMMAND?CB_REQ_POLL:s;
    }return s;
}
static inline bool cb_request_polling(CBRequestState s){return s==CB_REQ_POLL||s==CB_REQ_POLL_THEN_COMMAND;}
static inline bool cb_request_busy(CBRequestState s){return s==CB_REQ_COMMAND||s==CB_REQ_POLL_THEN_COMMAND;}
typedef enum { CB_TARGET_ABSENT,CB_TARGET_UNCERTAIN,CB_TARGET_VERIFIED } CBTargetState;
typedef enum { CB_TARGET_INVALIDATE,CB_TARGET_LOST,CB_TARGET_ACCEPT } CBTargetEvent;
static inline CBTargetState cb_target_transition(CBTargetState s,CBTargetEvent e){
    (void)s;switch(e){case CB_TARGET_INVALIDATE:return CB_TARGET_ABSENT;case CB_TARGET_LOST:return CB_TARGET_UNCERTAIN;case CB_TARGET_ACCEPT:return CB_TARGET_VERIFIED;}return CB_TARGET_ABSENT;
}
typedef enum { CB_SEEK_IDLE,CB_SEEK_QUEUED,CB_SEEK_DELIVERED,CB_SEEK_CONFIRMED,CB_SEEK_REJECTED,CB_SEEK_TIMEOUT,CB_SEEK_CANCELLED } CBSeekState;
static inline bool cb_seek_pending(CBSeekState s){return s==CB_SEEK_QUEUED||s==CB_SEEK_DELIVERED;}
#endif
