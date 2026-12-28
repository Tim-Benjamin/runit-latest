-- RunIt · Status boosts go up to 10,000,000, the same as shops and items.
alter table public.stories
  drop constraint stories_boost_views_check,
  drop constraint stories_boost_likes_check,
  add constraint stories_boost_views_check check (boost_views between 0 and 10000000),
  add constraint stories_boost_likes_check check (boost_likes between 0 and 10000000);
