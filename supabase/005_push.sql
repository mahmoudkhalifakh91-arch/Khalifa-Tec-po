-- أجهزة المديرين اللي بتستقبل إشعارات Push (FCM). شغّله مرة واحدة من SQL Editor.
create table if not exists public.device_tokens (
  token       text primary key,
  user_id     uuid not null references auth.users(id) on delete cascade,
  platform    text not null default 'android',
  updated_at  timestamptz not null default now()
);
create index if not exists device_tokens_user_idx on public.device_tokens(user_id);

-- مفيش وصول مباشر من التطبيق: RLS شغال من غير أي policy. التسجيل بيتم من الدالتين اللي تحت،
-- والقراءة والحذف للدالة send-push بس (service_role).
alter table public.device_tokens enable row level security;

create or replace function public.register_device(p_token text, p_platform text default 'android')
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'not authenticated';
  end if;
  if p_token is null or length(p_token) < 20 or length(p_token) > 4096 then
    raise exception 'bad token';
  end if;
  -- نفس الجهاز لو دخل عليه مستخدم تاني، التوكن بينتقل له
  insert into public.device_tokens (token, user_id, platform, updated_at)
  values (p_token, auth.uid(), coalesce(p_platform, 'android'), now())
  on conflict (token) do update
    set user_id = excluded.user_id, platform = excluded.platform, updated_at = now();
end;
$$;

create or replace function public.unregister_device(p_token text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  delete from public.device_tokens where token = p_token and user_id = auth.uid();
end;
$$;

revoke all on function public.register_device(text, text) from public, anon;
revoke all on function public.unregister_device(text) from public, anon;
grant execute on function public.register_device(text, text) to authenticated;
grant execute on function public.unregister_device(text) to authenticated;

grant usage on schema public to service_role;
grant select, delete on public.device_tokens to service_role;
