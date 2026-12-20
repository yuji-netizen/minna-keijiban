-- みんなの掲示板：Supabase の SQL Editor に貼り付けて一度だけ実行してください。
-- 誰でも読めて書き込めますが、変更・削除はできません（削除は Supabase の管理画面から行います）。

create table if not exists public.threads (
  id uuid primary key default gen_random_uuid(),
  title text not null check (char_length(title) between 1 and 80),
  created_at timestamptz not null default now(),
  last_at timestamptz not null default now(),
  post_count int not null default 0
);

create table if not exists public.posts (
  id uuid primary key default gen_random_uuid(),
  thread_id uuid not null references public.threads(id) on delete cascade,
  name text not null default '' check (char_length(name) <= 24),
  body text not null check (char_length(body) between 1 and 2000),
  created_at timestamptz not null default now()
);

create index if not exists posts_thread_idx on public.posts (thread_id, created_at);
create index if not exists threads_last_idx on public.threads (last_at desc);

-- 新しいスレッドは件数0・現在時刻から始める（クライアントが値を偽れないように）
create or replace function public.threads_before_insert() returns trigger
language plpgsql as $$
begin
  new.post_count := 0;
  new.created_at := now();
  new.last_at := now();
  return new;
end $$;

drop trigger if exists threads_bi on public.threads;
create trigger threads_bi before insert on public.threads
  for each row execute function public.threads_before_insert();

-- 書き込みがあったらスレッドの件数と最終書き込み時刻を更新
create or replace function public.posts_after_insert() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  update public.threads
     set post_count = post_count + 1, last_at = new.created_at
   where id = new.thread_id;
  return new;
end $$;

create or replace function public.posts_before_insert() returns trigger
language plpgsql as $$
begin
  new.created_at := now();
  return new;
end $$;

drop trigger if exists posts_bi on public.posts;
create trigger posts_bi before insert on public.posts
  for each row execute function public.posts_before_insert();

drop trigger if exists posts_ai on public.posts;
create trigger posts_ai after insert on public.posts
  for each row execute function public.posts_after_insert();

-- 行レベルセキュリティ：読む・追加するだけ許可
alter table public.threads enable row level security;
alter table public.posts enable row level security;

drop policy if exists "threads read" on public.threads;
drop policy if exists "threads insert" on public.threads;
drop policy if exists "posts read" on public.posts;
drop policy if exists "posts insert" on public.posts;

create policy "threads read"   on public.threads for select to anon, authenticated using (true);
create policy "threads insert" on public.threads for insert to anon, authenticated with check (true);
create policy "posts read"     on public.posts   for select to anon, authenticated using (true);
create policy "posts insert"   on public.posts   for insert to anon, authenticated with check (true);

-- 匿名ユーザー（anon）にテーブルを読む・追加する権限を付ける
grant usage on schema public to anon, authenticated;
grant select, insert on public.threads to anon, authenticated;
grant select, insert on public.posts to anon, authenticated;

-- リアルタイム更新を有効化
do $$
begin
  begin alter publication supabase_realtime add table public.threads; exception when duplicate_object then null; end;
  begin alter publication supabase_realtime add table public.posts;   exception when duplicate_object then null; end;
end $$;
