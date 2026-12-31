-- Run this in Supabase Dashboard -> SQL Editor.
create table if not exists public.focus_records (
  id text primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  kind text not null check (kind in ('task', 'schedule', 'session')),
  data jsonb not null default '{}'::jsonb,
  deleted boolean not null default false,
  updated_at timestamptz not null default now()
);

alter table public.focus_records enable row level security;

drop policy if exists "Users can read own focus records" on public.focus_records;
create policy "Users can read own focus records" on public.focus_records
  for select to authenticated using (auth.uid() = user_id);

drop policy if exists "Users can insert own focus records" on public.focus_records;
create policy "Users can insert own focus records" on public.focus_records
  for insert to authenticated with check (auth.uid() = user_id);

drop policy if exists "Users can update own focus records" on public.focus_records;
create policy "Users can update own focus records" on public.focus_records
  for update to authenticated using (auth.uid() = user_id) with check (auth.uid() = user_id);

drop policy if exists "Users can delete own focus records" on public.focus_records;
create policy "Users can delete own focus records" on public.focus_records
  for delete to authenticated using (auth.uid() = user_id);

create index if not exists focus_records_user_updated_idx on public.focus_records(user_id, updated_at desc);
