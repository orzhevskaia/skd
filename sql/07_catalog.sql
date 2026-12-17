-- Независимые подзапросы вычисляют контекст сеанса один раз на запрос.
CREATE OR REPLACE VIEW public.skd_catalog WITH (security_barrier=true) AS
 SELECT m.* FROM public.data_mart m
 WHERE CASE (SELECT public.skd_role())
  WHEN 'Пользователь' THEN m.status='Опубликована'
  WHEN 'Владелец данных' THEN m.owner_id=(SELECT public.skd_actor())
  WHEN 'Разработчик' THEN m.developer_id=(SELECT public.skd_actor())
  ELSE false
 END;
