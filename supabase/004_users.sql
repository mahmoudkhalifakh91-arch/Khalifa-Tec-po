-- صلاحيات دالة إدارة المستخدمين (manage-users). شغّله مرة واحدة.
grant usage on schema public to service_role;
grant select, insert, update on public.profiles to service_role;
