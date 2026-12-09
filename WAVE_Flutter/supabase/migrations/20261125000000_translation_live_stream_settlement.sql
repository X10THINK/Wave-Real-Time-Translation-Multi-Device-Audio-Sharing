-- WAVE translation-only streaming usage adjustment.
-- Required for /v1/room-live. Deploy ONLY after reviewing existing migrations.
-- One reserve per target-language pipeline per 1000ms of input sent to AI;
-- refund unused milliseconds when MIC stops or provider fails.
-- NO authorization to client roles; exclusively called by gateway service_role.
alter table public.wave_translation_usage
  add column if not exists processed_ms integer;

create or replace function public.wave_settle_live_translation_credit(
  p_segment text, p_processed_ms integer
) returns jsonb language plpgsql security invoker set search_path = '' as $$
declare item public.wave_translation_usage%rowtype;
declare refunded integer;
begin
  select * into item from public.wave_translation_usage
    where segment_key = p_segment for update;
  if not found then
    return jsonb_build_object('settled',false);
  end if;
  if item.status != 'reserved' then
    return jsonb_build_object('settled',true,'processed_ms',item.processed_ms);
  end if;
  if p_processed_ms is null or p_processed_ms < 0 or p_processed_ms > item.reserved_ms then
    return jsonb_build_object('settled',false);
  end if;
  refunded := item.reserved_ms - p_processed_ms;
  if refunded > 0 then
    update public.wave_translation_wallets
      set remaining_ms=remaining_ms + refunded, updated_at=now()
      where user_id=item.host_user_id;
  end if;
  update public.wave_translation_usage
    set processed_ms=p_processed_ms,
      status=case when p_processed_ms=0 then 'refunded' else 'processed' end,
      settled_at=now()
    where segment_key=p_segment;
  return jsonb_build_object('settled',true,'processed_ms',p_processed_ms);
end $$;

revoke all on function public.wave_settle_live_translation_credit(text,integer)
  from public,anon,authenticated;
grant execute on function public.wave_settle_live_translation_credit(text,integer)
  to service_role;
