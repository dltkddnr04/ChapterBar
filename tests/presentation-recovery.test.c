#include "../src/interaction.h"
#include <assert.h>
#include <stdio.h>
int main(void){
    // Recorded failure: Finder frontmost, unobscured Safari fullscreen.
    assert(tb_safari_context(false,true,true)==TB_SAFARI_FULLSCREEN_ONLY);
    assert(tb_safari_target_allowed(TB_SAFARI_FULLSCREEN_ONLY,true));
    assert(!tb_safari_target_allowed(TB_SAFARI_FULLSCREEN_ONLY,false));
    assert(tb_session_phase(true,tb_safari_context(false,true,true)!=TB_SAFARI_NONE,false,false,false,false,false)==TB_SESSION_DISCOVERY);
    assert(tb_safari_context(false,true,false)==TB_SAFARI_NONE);
    assert(tb_safari_context(false,false,true)==TB_SAFARI_NONE);
    assert(tb_safari_context(true,false,false)==TB_SAFARI_FOREGROUND);
    assert(tb_safari_target_allowed(TB_SAFARI_FOREGROUND,false));
    assert(!tb_safari_target_allowed(TB_SAFARI_NONE,true));
    assert(!tb_rearm_presentation(false,false,false,false,false));
    assert(!tb_rearm_presentation(true,true,true,true,false));
    assert(tb_rearm_presentation(true,true,false,true,false));
    assert(tb_rearm_presentation(true,true,true,false,false));
    assert(tb_rearm_presentation(true,false,true,true,false));
    assert(tb_rearm_presentation(true,true,true,true,true));
    assert(tb_route_audit_due(0,.1)); // New presentation, even at low uptime.
    assert(!tb_route_audit_due(1,1.79));
    assert(tb_route_audit_due(1,1.8));
    assert(tb_route_audit_due(2,1));
    assert(tb_rediscover_route(false,false,true));
    assert(!tb_rediscover_route(true,false,true));
    assert(!tb_rediscover_route(true,true,true)); // Never repeat an ambiguous command.
    assert(tb_rediscover_route(true,true,false));
    assert(!tb_rediscover_route(false,false,false));
    assert(tb_session_phase(false,true,false,false,false,true,false)==TB_SESSION_DISABLED);
    assert(tb_session_phase(true,false,false,false,false,true,false)==TB_SESSION_BACKGROUND);
    assert(tb_session_phase(true,true,true,false,false,true,false)==TB_SESSION_SETUP);
    assert(tb_session_phase(true,true,false,true,false,true,true)==TB_SESSION_BACKOFF);
    assert(!tb_session_can_send(TB_SESSION_BACKOFF));
    assert(!tb_session_can_send(TB_SESSION_UNCERTAIN));
    assert(tb_session_can_send(TB_SESSION_IDLE)&&tb_session_can_send(TB_SESSION_INTERACTIVE));
    assert(!tb_presentation_retry(true,false,false,.149,0));
    assert(tb_presentation_retry(true,false,false,.151,0));
    assert(tb_presentation_retry(true,false,false,.7,0));
    assert(tb_transition_active(10.0,10.6));
    assert(!tb_transition_active(10.6,10.6));
    assert(!tb_transition_active(NAN,10.6));
    TBSessionSchedule schedule={.phase=TB_SESSION_BACKGROUND,.now=10,.lastPoll=10,.transitioning=true,.previewAt=INFINITY,.timeoutAt=INFINITY};
    assert(tb_session_wake_at(schedule)==10.025);
    schedule.transitioning=false;
    assert(isinf(tb_session_wake_at(schedule)));
    schedule.finder=true;assert(tb_session_wake_at(schedule)==10.25);
    schedule.phase=TB_SESSION_DISCOVERY;assert(tb_session_wake_at(schedule)==10.20);
    schedule.transitioning=true;assert(tb_session_wake_at(schedule)==10.025);
    schedule.readyAt=10.05;assert(tb_session_wake_at(schedule)==10.05);
    schedule.phase=TB_SESSION_DISABLED;assert(isinf(tb_session_wake_at(schedule)));
    schedule.phase=tb_session_phase(true,false,true,false,false,false,false);
    assert(schedule.finder&&schedule.transitioning);
    assert(schedule.phase==TB_SESSION_SETUP&&isinf(tb_session_wake_at(schedule)));
    schedule.phase=TB_SESSION_BACKOFF;schedule.readyAt=11.0;
    assert(tb_session_wake_at(schedule)==11.0);
    assert(tb_transition_poll_interval(false,false,false,false,true)==.025);
    assert(tb_transition_poll_interval(false,false,false,false,false)==.20);
    assert(tb_transition_poll_interval(true,false,true,false,true)==CB_ANIMATION_FRAME_INTERVAL);
    assert(tb_fullscreen_scan_interval(false,false,false)==.80);
    assert(tb_fullscreen_scan_interval(true,true,false)==.20);
    assert(tb_fullscreen_scan_interval(false,true,true)==.10);
    assert(tb_fullscreen_scan_interval(true,true,true)==.10);
    assert(tb_fullscreen_scan_interval(false,false,true)==.20);
    assert(tb_presentation_retry(true,false,false,.7,1));
    assert(!tb_presentation_retry(true,false,false,.7,2));
    assert(tb_presentation_retry(true,false,false,1.31,2));
    assert(tb_presentation_retry(true,false,false,2.61,3));
    assert(tb_presentation_retry(true,false,false,5.21,4));
    assert(tb_presentation_retry(true,false,false,5.21,5));
    assert(tb_presentation_retry(true,false,false,100,TB_PRESENTATION_RETRY_LIMIT));
    assert(!tb_presentation_retry(true,false,false,1,TB_PRESENTATION_RETRY_LIMIT));
    assert(!tb_presentation_retry(true,true,false,.7,0));
    assert(!tb_presentation_retry(true,false,true,.7,0));
    puts("PASS: fullscreen/tab rearm and read-only route recovery");return 0;
}
