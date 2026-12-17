-- PostgreSQL; run after 01_create_tables_singular.sql and 02_insert_data.sql.
-- Служебные процедуры. Доступ приложению только через обёртки 05_roles.sql.
BEGIN;
ALTER DEFAULT PRIVILEGES REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;
CREATE OR REPLACE FUNCTION calculate_quality_score(p_mart integer) RETURNS numeric LANGUAGE sql STABLE SET search_path=pg_catalog,public,pg_temp AS $$
 SELECT CASE WHEN count(r.rule_id)>0 AND count(r.rule_id)=count(d.score)
 THEN round(100.0*sum(r.weight*d.score)/nullif(sum(r.weight),0),2) END
 FROM dq_rule r LEFT JOIN LATERAL (SELECT score FROM dq_result WHERE rule_id=r.rule_id ORDER BY checked_at DESC,result_id DESC LIMIT 1) d ON true WHERE r.mart_id=p_mart;
$$;
CREATE OR REPLACE PROCEDURE register_dq_result(p_actor integer,p_rule integer,p_checked bigint,p_errors bigint) LANGUAGE plpgsql SET search_path=pg_catalog,public,pg_temp AS $$
DECLARE v_threshold numeric; v_rate numeric;
BEGIN
 SELECT r.error_threshold INTO v_threshold FROM dq_rule r JOIN data_mart m USING(mart_id) JOIN app_user u ON u.user_id=m.developer_id JOIN role a USING(role_id) WHERE r.rule_id=p_rule AND u.user_id=p_actor AND u.is_active AND a.role_name='Разработчик' FOR SHARE OF r,m;
 IF NOT FOUND THEN RAISE EXCEPTION 'Нет полномочий или правило не найдено' USING ERRCODE='42501'; END IF;
 IF p_checked IS NULL OR p_errors IS NULL OR p_checked<=0 OR p_errors<0 OR p_errors>p_checked THEN RAISE EXCEPTION 'Некорректное количество записей' USING ERRCODE='22023'; END IF;
 v_rate:=100.0*p_errors/p_checked;
 INSERT INTO dq_result(rule_id,checked_count,error_count,error_rate,threshold_snapshot,status,score) VALUES(p_rule,p_checked,p_errors,v_rate,v_threshold,CASE WHEN v_rate<=v_threshold THEN 'Пройдена' ELSE 'Не пройдена' END,CASE WHEN v_rate<=v_threshold THEN 1 ELSE 0 END);
END; $$;
CREATE OR REPLACE FUNCTION notify_dq_failure() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,public,pg_temp AS $$
BEGIN
 IF NEW.error_rate>NEW.threshold_snapshot THEN
 INSERT INTO notification(recipient_id,content) SELECT DISTINCT u.user_id,format('Превышен порог DQ: результат %s, правило %s',NEW.result_id,NEW.rule_id) FROM dq_rule r JOIN data_mart m USING(mart_id) JOIN app_user u ON u.user_id IN(m.owner_id,m.developer_id) WHERE r.rule_id=NEW.rule_id;
 END IF; RETURN NEW;
END; $$;
CREATE OR REPLACE PROCEDURE update_dq_rule(p_actor integer,p_rule integer,p_threshold numeric,p_weight integer) LANGUAGE plpgsql SET search_path=pg_catalog,public,pg_temp AS $$
BEGIN
 PERFORM 1 FROM dq_rule r JOIN data_mart m USING(mart_id) JOIN app_user u ON u.user_id=m.owner_id JOIN role a USING(role_id) WHERE r.rule_id=p_rule AND u.user_id=p_actor AND u.is_active AND a.role_name='Владелец данных' FOR UPDATE OF r,m;
 IF NOT FOUND THEN RAISE EXCEPTION 'Нет полномочий' USING ERRCODE='42501'; END IF;
 UPDATE dq_rule SET error_threshold=p_threshold,weight=p_weight WHERE rule_id=p_rule;
END; $$;
CREATE OR REPLACE FUNCTION audit_dq_change() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,public,pg_temp AS $$
DECLARE v_actor integer; v_mart data_mart%ROWTYPE;
BEGIN
 IF NEW IS NOT DISTINCT FROM OLD THEN RETURN NEW; END IF;
 SELECT * INTO v_mart FROM data_mart WHERE mart_id=NEW.mart_id;
 IF v_mart.status='Опубликована' THEN
 v_actor:=public.skd_actor();
 IF v_actor IS NULL THEN RAISE EXCEPTION 'Не указан автор изменения' USING ERRCODE='42501'; END IF;
 INSERT INTO audit_log(object_type,object_id,old_value,new_value,author_id) VALUES('DQ-правило',NEW.rule_id,row_to_json(OLD)::text,row_to_json(NEW)::text,v_actor);
 IF OLD.is_critical OR NEW.is_critical THEN
 INSERT INTO notification(recipient_id,content) SELECT DISTINCT q.requester_id,format('Изменено критическое DQ-правило %s',NEW.rule_id) FROM access_request q JOIN granted_access g USING(request_id) WHERE q.mart_id=NEW.mart_id AND g.revoked_at IS NULL;
 END IF; END IF; RETURN NEW;
END; $$;
CREATE OR REPLACE FUNCTION protect_history() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,public,pg_temp AS $$ BEGIN RAISE EXCEPTION 'Исторические записи неизменяемы' USING ERRCODE='42501'; END; $$;
DROP TRIGGER IF EXISTS trg_dq_result_notification ON dq_result;
CREATE TRIGGER trg_dq_result_notification AFTER INSERT ON dq_result FOR EACH ROW EXECUTE FUNCTION notify_dq_failure();
DROP TRIGGER IF EXISTS trg_dq_rule_audit ON dq_rule;
CREATE TRIGGER trg_dq_rule_audit AFTER INSERT OR UPDATE ON dq_rule FOR EACH ROW EXECUTE FUNCTION audit_dq_change();
DROP TRIGGER IF EXISTS trg_dq_result_protect ON dq_result;
CREATE TRIGGER trg_dq_result_protect BEFORE UPDATE OR DELETE ON dq_result FOR EACH ROW EXECUTE FUNCTION protect_history();
DROP TRIGGER IF EXISTS trg_audit_protect ON audit_log;
CREATE TRIGGER trg_audit_protect BEFORE UPDATE OR DELETE ON audit_log FOR EACH ROW EXECUTE FUNCTION protect_history();
COMMIT;
