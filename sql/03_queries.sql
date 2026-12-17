-- Q01. FR-04: опубликованные обычные витрины
SELECT mart_name, schema_name FROM data_mart WHERE status='Опубликована' AND NOT is_restricted ORDER BY mart_name;
-- Q02. FR-14: активные пользователи и роли
SELECT u.login, r.role_name FROM app_user u JOIN role r USING(role_id) WHERE u.is_active ORDER BY u.user_id;
-- Q03. FR-04/12: поиск атрибута по синониму термина
SELECT m.mart_name,a.attribute_name,t.term_name FROM term_synonym s JOIN glossary_term t USING(term_id) JOIN attribute_term x USING(term_id) JOIN mart_attribute a USING(attribute_id) JOIN data_mart m USING(mart_id) WHERE s.synonym ILIKE '%оборот%' AND m.status='Опубликована';
-- Q04. FR-06: очередь владельца продаж (пользователь 1)
SELECT q.request_id,m.mart_name,u.login FROM access_request q JOIN data_mart m USING(mart_id) JOIN app_user u ON u.user_id=q.requester_id WHERE m.owner_id=1 AND q.status='На согласовании владельцем' ORDER BY q.created_at;
-- Q05. FR-06: очередь ИБ
SELECT q.request_id,m.mart_name FROM access_request q JOIN data_mart m USING(mart_id) WHERE q.status='На согласовании ИБ' AND m.is_restricted ORDER BY q.created_at;
-- Q06. FR-15: действующие доступы
SELECT g.access_id,u.login,m.mart_name FROM granted_access g JOIN access_request q USING(request_id) JOIN app_user u ON u.user_id=q.requester_id JOIN data_mart m USING(mart_id) WHERE g.revoked_at IS NULL ORDER BY g.access_id;
-- Q07. FR-13: число заявок по статусам
SELECT status,COUNT(*) AS request_count FROM access_request GROUP BY status ORDER BY status;
-- Q08. FR-13: витрины с двумя и более одобренными заявками
SELECT m.mart_name,COUNT(*) AS approved_count FROM data_mart m JOIN access_request q USING(mart_id) WHERE q.status='Одобрена' GROUP BY m.mart_id,m.mart_name HAVING COUNT(*)>=2 ORDER BY m.mart_id;
-- Q09. FR-10: история проверок с превышением исторического порога
SELECT d.result_id,r.rule_name,d.error_rate,d.threshold_snapshot FROM dq_result d JOIN dq_rule r USING(rule_id) WHERE d.error_rate>d.threshold_snapshot ORDER BY d.checked_at;
-- Q10. FR-09: витрины без владельца или правила
SELECT m.mart_name FROM data_mart m WHERE m.status IN ('Разработка','Тестирование') AND (m.owner_id IS NULL OR NOT EXISTS (SELECT 1 FROM dq_rule r WHERE r.mart_id=m.mart_id)) ORDER BY m.mart_id;
-- Q11. FR-15: непрочитанные уведомления пользователя analyst1
SELECT n.notification_id,n.content FROM notification n JOIN app_user u ON u.user_id=n.recipient_id WHERE u.login='analyst1' AND NOT n.is_read ORDER BY n.created_at;
-- Q12. FR-07/15: журнал аудита с авторами
SELECT a.audit_id,a.object_type,a.old_value,a.new_value,u.login FROM audit_log a JOIN app_user u ON u.user_id=a.author_id ORDER BY a.changed_at;
-- Q13. FR-03: интегральный скоринг по последним результатам и текущим весам
WITH latest AS (
 SELECT rule_id,score,ROW_NUMBER() OVER(PARTITION BY rule_id ORDER BY checked_at DESC,result_id DESC) AS rn FROM dq_result
)
SELECT m.mart_name,COUNT(r.rule_id) AS rule_count,COUNT(l.score) AS result_count,
 CASE WHEN COUNT(r.rule_id)>0 AND COUNT(r.rule_id)=COUNT(l.score)
 THEN ROUND(100.0*SUM(r.weight*l.score)/NULLIF(SUM(r.weight),0),2) END AS quality_score
FROM data_mart m LEFT JOIN dq_rule r USING(mart_id) LEFT JOIN latest l ON l.rule_id=r.rule_id AND l.rn=1
GROUP BY m.mart_id,m.mart_name ORDER BY m.mart_id;
-- Q14. FR-15: собственные заявки и состояние доступа
SELECT q.request_id,m.mart_name,q.status,CASE WHEN g.access_id IS NULL THEN 'Не зарегистрирован' WHEN g.revoked_at IS NULL THEN 'Действует' ELSE 'Прекращён' END AS access_state FROM access_request q JOIN app_user u ON u.user_id=q.requester_id JOIN data_mart m USING(mart_id) LEFT JOIN granted_access g USING(request_id) WHERE u.login='analyst2' ORDER BY q.request_id;
