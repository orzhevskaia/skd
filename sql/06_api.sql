BEGIN;
CREATE INDEX latest ON dq_result(rule_id,checked_at DESC,result_id DESC);
ALTER TABLE dq_result ALTER checked_at SET DEFAULT clock_timestamp();
ALTER TABLE mart_attribute ADD UNIQUE(mart_id,attribute_id);
ALTER TABLE dq_rule ADD FOREIGN KEY(mart_id,attribute_id) REFERENCES mart_attribute(mart_id,attribute_id);
CREATE TRIGGER freeze_audit BEFORE TRUNCATE ON audit_log FOR EACH STATEMENT EXECUTE FUNCTION protect_history();
CREATE TRIGGER freeze_result BEFORE TRUNCATE ON dq_result FOR EACH STATEMENT EXECUTE FUNCTION protect_history();

CREATE VIEW skd_attributes WITH (security_barrier=true) AS SELECT * FROM mart_attribute WHERE skd_can_view_mart(mart_id);
CREATE VIEW skd_rules WITH (security_barrier=true) AS SELECT * FROM dq_rule WHERE skd_can_view_mart(mart_id);
CREATE VIEW skd_owners WITH (security_barrier=true) AS SELECT user_id,full_name FROM app_user WHERE is_active AND role_id=1 AND skd_role()='Разработчик';
CREATE VIEW skd_decisions WITH (security_barrier=true) AS SELECT * FROM approval WHERE request_id IN (SELECT request_id FROM skd_my_request);
CREATE VIEW skd_terms WITH (security_barrier=true) AS
 SELECT t.*,array(SELECT synonym FROM term_synonym s WHERE s.term_id=t.term_id) synonyms,
 array(SELECT tag FROM term_tag s WHERE s.term_id=t.term_id) tags,
 array(SELECT second_term_id FROM related_term WHERE first_term_id=t.term_id) related,
 array(SELECT attribute_id FROM attribute_term JOIN skd_attributes USING(attribute_id) WHERE term_id=t.term_id) attributes
 FROM skd_glossary t;
CREATE VIEW skd_quality_report AS SELECT mart_id,mart_name,calculate_quality_score(mart_id) quality_score FROM skd_catalog;
CREATE VIEW skd_request_report AS SELECT mart_id,status,count(*) total FROM skd_my_request GROUP BY mart_id,status;
GRANT SELECT ON skd_attributes,skd_rules TO skd_developer,skd_owner,skd_user;
GRANT SELECT ON skd_terms,skd_decisions TO skd_developer,skd_owner,skd_user,skd_admin,skd_security;
GRANT SELECT ON skd_quality_report,skd_request_report TO skd_owner,skd_developer;
GRANT SELECT ON skd_owners TO skd_developer;

CREATE FUNCTION search_catalog(q text) RETURNS TABLE(mart_id int,mart_name varchar,attribute_id int,attribute_name varchar,description text)
 LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog,public,pg_temp AS $$
 SELECT DISTINCT m.mart_id,m.mart_name,a.attribute_id,a.attribute_name,m.description
 FROM public.skd_catalog m LEFT JOIN public.mart_attribute a USING(mart_id)
 LEFT JOIN public.attribute_term l USING(attribute_id) LEFT JOIN public.glossary_term t USING(term_id)
 LEFT JOIN public.term_tag g USING(term_id) LEFT JOIN public.term_synonym s USING(term_id)
 WHERE m.status='Опубликована' AND strpos(lower(concat_ws(' ',m.mart_name,m.description,m.purpose,m.key_metrics,a.attribute_name,a.description,t.term_name,t.definition,g.tag,s.synonym)),lower(q))>0
$$;
GRANT EXECUTE ON FUNCTION search_catalog TO skd_owner,skd_user,skd_developer;

-- BEGIN DEMO
CREATE SCHEMA demo;
REVOKE ALL ON SCHEMA demo FROM PUBLIC;
CREATE TABLE demo.sales (row_id integer PRIMARY KEY, sale_id bigint, amount numeric);
CREATE TABLE demo.inventory (row_id integer PRIMARY KEY, stock_qty integer);
CREATE TABLE demo.customers (row_id integer PRIMARY KEY, customer_id bigint);
CREATE TABLE demo.assortment (row_id integer PRIMARY KEY, sku text);

INSERT INTO demo.sales SELECT i,i,CASE WHEN i<=35 THEN -i ELSE i END FROM generate_series(1,1000) i;
INSERT INTO demo.inventory SELECT i,CASE WHEN i<=35 THEN -i ELSE i END FROM generate_series(1,1000) i;
INSERT INTO demo.customers SELECT i,nullif(i,1) FROM generate_series(1,1000) i;
INSERT INTO demo.assortment SELECT i,CASE WHEN i>1 THEN 'SKU-'||i END FROM generate_series(1,1000) i;

GRANT USAGE ON SCHEMA demo TO skd_developer;
GRANT SELECT ON demo.sales,demo.inventory,demo.customers,demo.assortment TO skd_developer;
GRANT UPDATE(sale_id,amount) ON demo.sales TO skd_developer;
GRANT UPDATE(stock_qty) ON demo.inventory TO skd_developer;
GRANT UPDATE(customer_id) ON demo.customers TO skd_developer;
GRANT UPDATE(sku) ON demo.assortment TO skd_developer;

CREATE OR REPLACE PROCEDURE public.run_sample(r int) LANGUAGE plpgsql SECURITY DEFINER
 SET search_path=pg_catalog,public,pg_temp AS $$
DECLARE kind text; src text; col text; n bigint; bad bigint; expr text;
BEGIN
 -- Только фиксированные пары идентификаторов из учебного каталога.
 SELECT q.check_type,m.tab,m.attr INTO kind,src,col
 FROM public.skd_rules q
 LEFT JOIN (VALUES (1,1,'sales','sale_id'),(1,2,'sales','amount'),
                   (2,3,'inventory','stock_qty'),(3,4,'customers','customer_id'),
                   (4,5,'assortment','sku')) m(mart,attr_id,tab,attr)
 ON (q.mart_id,q.attribute_id)=(m.mart,m.attr_id)
 WHERE q.rule_id=r FOR SHARE OF q;
 IF NOT FOUND THEN RAISE insufficient_privilege; END IF;
 IF src IS NULL THEN RAISE EXCEPTION 'Для атрибута нет учебных данных. Используйте ручной ввод.'; END IF;
 CASE
 WHEN kind='Уникальность' THEN expr:='count(%1$I)-count(DISTINCT %1$I)';
 WHEN kind='Полнота' THEN expr:='count(*)-count(%1$I)';
 WHEN kind='Диапазон' AND col<>'sku' THEN expr:='count(*) FILTER (WHERE %1$I<0)';
 ELSE RAISE EXCEPTION 'Для этого типа проверки и атрибута используйте ручной ввод.';
 END CASE;
 EXECUTE format('SELECT count(*), '||expr||' FROM demo.%2$I',col,src) INTO n,bad;
 IF n=0 THEN RAISE EXCEPTION 'Учебная таблица пуста'; END IF;
 CALL public.register_dq_result(r,n,bad);
END $$;
REVOKE ALL ON PROCEDURE public.run_sample(int) FROM PUBLIC;
GRANT EXECUTE ON PROCEDURE public.run_sample(int) TO skd_developer;
-- END DEMO
CREATE PROCEDURE save_mart(id int,n text,src text,sch text,f text,sz bigint,own int,restricted boolean)
 LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,pg_temp AS $$
BEGIN
 IF skd_role() IS DISTINCT FROM 'Разработчик' OR (own IS NOT NULL AND NOT EXISTS(SELECT FROM skd_owners WHERE user_id=own)) THEN RAISE insufficient_privilege; END IF;
 IF id IS NULL THEN
 INSERT INTO data_mart(mart_name,source,schema_name,refresh_frequency,size_bytes,owner_id,is_restricted,developer_id) VALUES(n,src,sch,f,sz,own,restricted,skd_actor());
 ELSE
 UPDATE data_mart SET mart_name=n,source=src,schema_name=sch,refresh_frequency=f,size_bytes=sz,owner_id=own,is_restricted=restricted
 WHERE mart_id=id AND developer_id=skd_actor() AND (is_restricted=restricted OR status IN ('Разработка','Тестирование'));
 IF NOT FOUND THEN RAISE insufficient_privilege; END IF;
 END IF;
END $$;
CREATE PROCEDURE save_attribute(m int,id int,n text,t text,d text) LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,pg_temp AS $$
BEGIN
 IF skd_role() IS DISTINCT FROM 'Разработчик' OR NOT skd_can_view_mart(m) THEN RAISE insufficient_privilege; END IF;
 IF id IS NULL THEN INSERT INTO mart_attribute(mart_id,attribute_name,data_type,description) VALUES(m,n,t,d);
 ELSE UPDATE mart_attribute SET attribute_name=n,data_type=t,description=d WHERE mart_id=m AND attribute_id=id;
 IF NOT FOUND THEN RAISE insufficient_privilege; END IF; END IF;
END $$;
CREATE PROCEDURE edit_rule(id int,n text,t text,d text,f text,c boolean,a int) LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,pg_temp AS $$
BEGIN
 UPDATE dq_rule SET rule_name=n,check_type=t,description=d,frequency=f,is_critical=c,attribute_id=a WHERE rule_id=id AND skd_role()='Разработчик' AND skd_can_view_mart(mart_id);
 IF NOT FOUND THEN RAISE insufficient_privilege; END IF;
END $$;
CREATE PROCEDURE save_term(id int,n text,d text,s text,g text,l text,a text) LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,pg_temp AS $$
BEGIN
 IF skd_role() IS DISTINCT FROM 'Разработчик' THEN RAISE insufficient_privilege; END IF;
 IF id IS NULL THEN INSERT INTO glossary_term(term_name,definition) VALUES(n,d) RETURNING term_id INTO id;
 ELSE UPDATE glossary_term SET term_name=n,definition=d WHERE term_id=id;
 IF NOT FOUND THEN RAISE EXCEPTION 'Нет термина'; END IF; END IF;
 DELETE FROM term_synonym WHERE term_id=id;
 DELETE FROM term_tag WHERE term_id=id;
 DELETE FROM related_term WHERE first_term_id=id;
 DELETE FROM attribute_term WHERE term_id=id AND attribute_id IN (SELECT attribute_id FROM skd_attributes);
 INSERT INTO term_synonym SELECT id,trim(x) FROM unnest(string_to_array(s,',')) x;
 INSERT INTO term_tag SELECT id,trim(x) FROM unnest(string_to_array(g,',')) x;
 INSERT INTO related_term SELECT id,unnest(string_to_array(l,',')::int[]);
 IF EXISTS(SELECT unnest(string_to_array(a,',')::int[]) EXCEPT SELECT attribute_id FROM skd_attributes) THEN RAISE insufficient_privilege; END IF;
 INSERT INTO attribute_term SELECT unnest(string_to_array(a,',')::int[]),id;
END $$;
GRANT EXECUTE ON PROCEDURE run_sample,save_mart,save_attribute,edit_rule,save_term TO skd_developer;
CREATE PROCEDURE publish(m int,archive boolean) LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,pg_temp AS $$
BEGIN
 UPDATE data_mart SET status=CASE WHEN archive THEN 'Архив' ELSE 'Опубликована' END
 WHERE mart_id=m AND owner_id=skd_actor() AND skd_role()='Владелец данных'
 AND ((archive AND status='Опубликована') OR (NOT archive AND status IN ('Разработка','Тестирование') AND EXISTS(SELECT FROM dq_rule WHERE mart_id=m)));
 IF NOT FOUND THEN RAISE EXCEPTION 'Проверьте владельца, статус и наличие правила'; END IF;
END $$;
CREATE PROCEDURE describe_mart(m int,d text,p text,k text) LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,pg_temp AS $$
BEGIN
 UPDATE data_mart SET description=d,purpose=p,key_metrics=k WHERE mart_id=m AND owner_id=skd_actor() AND skd_role()='Владелец данных';
 IF NOT FOUND THEN RAISE insufficient_privilege; END IF;
END $$;
CREATE FUNCTION audit_description() RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog,public,pg_temp AS $$
BEGIN
 INSERT INTO audit_log(object_type,object_id,old_value,new_value,author_id) VALUES('Витрина',NEW.mart_id,json_build_array(OLD.description,OLD.purpose,OLD.key_metrics),json_build_array(NEW.description,NEW.purpose,NEW.key_metrics),skd_actor());
 INSERT INTO notification(recipient_id,content) SELECT DISTINCT requester_id,'Изменено описание: '||NEW.mart_name FROM access_request JOIN granted_access USING(request_id) WHERE mart_id=NEW.mart_id AND revoked_at IS NULL;
 RETURN NEW;
END $$;
CREATE TRIGGER description_change AFTER UPDATE ON data_mart FOR EACH ROW WHEN(OLD.status='Опубликована' AND (OLD.description,OLD.purpose,OLD.key_metrics) IS DISTINCT FROM (NEW.description,NEW.purpose,NEW.key_metrics)) EXECUTE FUNCTION audit_description();
GRANT EXECUTE ON PROCEDURE publish,describe_mart TO skd_owner;

CREATE PROCEDURE submit_request(m int,b text) LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,pg_temp AS $$
BEGIN
 PERFORM FROM data_mart WHERE mart_id=m AND status='Опубликована' AND skd_role()='Пользователь' FOR SHARE;
 IF NOT FOUND THEN RAISE insufficient_privilege; END IF;
 INSERT INTO access_request(mart_id,requester_id,business_justification) VALUES(m,skd_actor(),b);
END $$;
GRANT EXECUTE ON PROCEDURE submit_request TO skd_user;
CREATE PROCEDURE decide(id int,ok boolean,reason text) LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,pg_temp AS $$
DECLARE q access_request; m data_mart; step text; target text;
BEGIN
 SELECT * INTO STRICT q FROM access_request WHERE request_id=id FOR UPDATE;
 SELECT * INTO STRICT m FROM data_mart WHERE mart_id=q.mart_id FOR SHARE;
 IF q.status='На согласовании владельцем' AND skd_role()='Владелец данных' AND m.owner_id=skd_actor() THEN step:='Владелец';
 ELSIF q.status='На согласовании ИБ' AND skd_role()='Специалист ИБ' THEN step:='Специалист ИБ';
 ELSE RAISE insufficient_privilege; END IF;
 IF ok IS NULL THEN RAISE EXCEPTION 'Укажите решение'; END IF;
 INSERT INTO approval(stage,decision,comment,request_id,approver_id) VALUES(step,CASE WHEN ok THEN 'Одобрено' ELSE 'Отклонено' END,reason,id,skd_actor());
 target:=CASE WHEN NOT ok THEN 'Отклонена' WHEN step='Владелец' AND m.is_restricted THEN 'На согласовании ИБ' ELSE 'Одобрена' END;
 UPDATE access_request SET status=target WHERE request_id=id;
 IF target<>'На согласовании ИБ' THEN
 INSERT INTO notification(recipient_id,content) VALUES(q.requester_id,concat_ws(' ','Заявка',id,target,reason));
 END IF;
END $$;
GRANT EXECUTE ON PROCEDURE decide TO skd_owner,skd_security;
CREATE PROCEDURE manage_access(id int,stop_access boolean) LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,pg_temp AS $$
BEGIN
 IF skd_role() IS DISTINCT FROM 'Администратор' THEN RAISE insufficient_privilege; END IF;
 IF stop_access THEN UPDATE granted_access SET revoked_at=clock_timestamp() WHERE request_id=id AND revoked_at IS NULL;
 ELSE
 INSERT INTO granted_access(request_id) SELECT id FROM access_request JOIN data_mart USING(mart_id)
 WHERE request_id=id AND access_request.status='Одобрена'
 AND EXISTS(SELECT FROM approval WHERE request_id=id AND stage='Владелец' AND decision='Одобрено')
 AND (NOT is_restricted OR EXISTS(SELECT FROM approval WHERE request_id=id AND stage='Специалист ИБ' AND decision='Одобрено'));
 END IF;
 IF NOT FOUND THEN RAISE EXCEPTION 'Нет согласования или активного доступа' USING ERRCODE='42501'; END IF;
END $$;
CREATE PROCEDURE account(u text,n text,d text,r int,active boolean,secret text) LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,pg_temp AS $$
DECLARE groups_list text[]:=ARRAY['skd_owner','skd_developer','skd_user','skd_security','skd_admin']; old_id int; old_role int;
BEGIN
 IF skd_role() IS DISTINCT FROM 'Администратор' OR u=session_user OR r IS NULL OR r NOT BETWEEN 1 AND 5 OR u!~'^[a-z][a-z0-9_]{2,40}$' THEN RAISE insufficient_privilege; END IF;
 SELECT user_id,role_id INTO old_id,old_role FROM app_user WHERE login=u FOR UPDATE;
 IF NOT FOUND THEN
 IF secret IS NULL OR secret NOT LIKE 'SCRAM-SHA-256$%' THEN RAISE EXCEPTION 'Задайте пароль'; END IF;
 EXECUTE format('CREATE ROLE %I NOLOGIN PASSWORD %L',u,secret);
 INSERT INTO app_user(login,full_name,department,role_id,is_active) VALUES(u,n,d,r,active);
 ELSE
 IF NOT EXISTS(SELECT FROM pg_roles WHERE rolname=u AND NOT rolsuper AND NOT rolcreaterole AND NOT rolcreatedb AND NOT rolreplication AND NOT rolbypassrls) THEN RAISE insufficient_privilege; END IF;
 IF old_role<>r AND EXISTS(SELECT FROM data_mart WHERE old_id IN(owner_id,developer_id)) THEN RAISE EXCEPTION 'Сначала смените ответственного'; END IF;
 EXECUTE format('REVOKE %I FROM %I',groups_list[old_role],u);
 UPDATE app_user SET role_id=r,is_active=active,full_name=n,department=d WHERE user_id=old_id;
 END IF;
 EXECUTE format('GRANT %I TO %I',groups_list[r],u);
 EXECUTE format('ALTER ROLE %I %s',u,CASE WHEN active THEN 'LOGIN' ELSE 'NOLOGIN' END);
END $$;
GRANT EXECUTE ON PROCEDURE manage_access,account TO skd_admin;
REVOKE EXECUTE ON ALL ROUTINES IN SCHEMA public FROM PUBLIC;
COMMIT;
