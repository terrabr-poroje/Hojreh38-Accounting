-- The RPC runs with the caller's RLS context; only the journal-posting primitive is elevated.
alter function public.record_own_purchase(uuid,uuid,uuid,text,timestamptz,numeric,numeric,numeric,numeric,text,text)
  security invoker;
