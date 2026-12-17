-- Run as trusted owner of all project objects in public, in a dedicated database.
-- PostgreSQL login names match app_user.login. Configure passwords separately.
BEGIN;
CREATE ROLE skd_owner NOLOGIN;
CREATE ROLE skd_developer NOLOGIN;
CREATE ROLE skd_user NOLOGIN;
CREATE ROLE skd_security NOLOGIN;
CREATE ROLE skd_admin NOLOGIN;
CREATE ROLE owner_sales LOGIN INHERIT;
CREATE ROLE owner_supply LOGIN INHERIT;
CREATE ROLE dev LOGIN INHERIT;
CREATE ROLE analyst1 LOGIN INHERIT;
CREATE ROLE analyst2 LOGIN INHERIT;
CREATE ROLE analyst3 LOGIN INHERIT;
CREATE ROLE security LOGIN INHERIT;
CREATE ROLE admin LOGIN INHERIT;
CREATE ROLE former NOLOGIN;
GRANT skd_owner TO owner_sales, owner_supply;
GRANT skd_developer TO dev;
GRANT skd_user TO analyst1, analyst2, analyst3, former;
GRANT skd_security TO security;
GRANT skd_admin TO admin;
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
REVOKE ALL ON ALL TABLES IN SCHEMA public FROM PUBLIC, skd_owner, skd_developer, skd_user, skd_security, skd_admin;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA public FROM PUBLIC, skd_owner, skd_developer, skd_user, skd_security, skd_admin;
REVOKE EXECUTE ON ALL ROUTINES IN SCHEMA public FROM PUBLIC, skd_owner, skd_developer, skd_user, skd_security, skd_admin;
ALTER DEFAULT PRIVILEGES IN SCHEMA public REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;
GRANT USAGE ON SCHEMA public TO skd_owner, skd_developer, skd_user, skd_security, skd_admin;
CREATE FUNCTION public.skd_actor() RETURNS integer LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
 SELECT user_id FROM public.app_user WHERE login=session_user::text AND is_active
$$;
CREATE FUNCTION public.skd_role() RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
 SELECT r.role_name::text FROM public.app_user u JOIN public.role r USING(role_id) WHERE u.user_id=public.skd_actor()
$$;
CREATE FUNCTION public.skd_can_view_mart(p_mart integer) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = pg_catalog, public, pg_temp AS $$
 SELECT EXISTS(SELECT 1 FROM public.data_mart m WHERE m.mart_id=p_mart AND ((public.skd_role()='Пользователь' AND m.status='Опубликована') OR (public.skd_role()='Владелец данных' AND m.owner_id=public.skd_actor()) OR (public.skd_role()='Разработчик' AND m.developer_id=public.skd_actor())))
$$;
CREATE VIEW public.skd_catalog WITH (security_barrier=true) AS SELECT m.* FROM public.data_mart m WHERE public.skd_can_view_mart(m.mart_id);
CREATE VIEW public.skd_quality_result WITH (security_barrier=true) AS SELECT d.* FROM public.dq_result d JOIN public.dq_rule r USING(rule_id) WHERE public.skd_can_view_mart(r.mart_id);
CREATE VIEW public.skd_my_notification WITH (security_barrier=true) AS SELECT * FROM public.notification WHERE recipient_id=public.skd_actor() WITH LOCAL CHECK OPTION;
CREATE VIEW public.skd_my_request WITH (security_barrier=true) AS SELECT q.* FROM public.access_request q WHERE (public.skd_role()='Пользователь' AND q.requester_id=public.skd_actor()) OR (public.skd_role() IN ('Владелец данных','Разработчик') AND public.skd_can_view_mart(q.mart_id)) OR public.skd_role()='Администратор' OR (public.skd_role()='Специалист ИБ' AND q.status='На согласовании ИБ');
CREATE VIEW public.skd_audit WITH (security_barrier=true) AS SELECT * FROM public.audit_log WHERE public.skd_role()='Администратор';
CREATE VIEW public.skd_glossary WITH (security_barrier=true) AS SELECT * FROM public.glossary_term WHERE public.skd_actor() IS NOT NULL;
CREATE VIEW public.skd_my_access WITH (security_barrier=true) AS SELECT g.* FROM public.granted_access g JOIN public.access_request q USING(request_id) WHERE (public.skd_role()='Пользователь' AND q.requester_id=public.skd_actor()) OR public.skd_role()='Администратор';
CREATE VIEW public.skd_accounts WITH (security_barrier=true) AS SELECT * FROM public.app_user WHERE public.skd_role()='Администратор';
-- Keep PR8 implementation private; expose wrappers with authenticated identity.
ALTER FUNCTION public.calculate_quality_score(integer) RENAME TO calculate_quality_score_internal;
ALTER PROCEDURE public.register_dq_result(integer,integer,bigint,bigint) RENAME TO register_dq_result_internal;
ALTER PROCEDURE public.update_dq_rule(integer,integer,numeric,integer) RENAME TO update_dq_rule_internal;
CREATE FUNCTION public.calculate_quality_score(p_mart integer) RETURNS numeric LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog,public,pg_temp AS $$ BEGIN
 IF NOT public.skd_can_view_mart(p_mart) THEN RAISE EXCEPTION 'Нет полномочий' USING ERRCODE='42501'; END IF;
 RETURN public.calculate_quality_score_internal(p_mart); END; $$;
CREATE PROCEDURE public.register_dq_result(p_rule integer,p_checked bigint,p_errors bigint) LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,pg_temp AS $$ BEGIN
 CALL public.register_dq_result_internal(public.skd_actor(),p_rule,p_checked,p_errors); END; $$;
CREATE PROCEDURE public.update_dq_rule(p_rule integer,p_threshold numeric,p_weight integer) LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,pg_temp AS $$ BEGIN
 CALL public.update_dq_rule_internal(public.skd_actor(),p_rule,p_threshold,p_weight); END; $$;
-- Creation of DQ rule with mandatory default threshold and weight.
CREATE PROCEDURE public.create_dq_rule(p_mart integer,p_name text,p_type text,p_description text,p_frequency text,p_critical boolean,p_attribute integer DEFAULT NULL) LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog,public,pg_temp AS $$ BEGIN
 IF public.skd_role() IS DISTINCT FROM 'Разработчик' OR NOT public.skd_can_view_mart(p_mart) THEN RAISE EXCEPTION 'Нет полномочий' USING ERRCODE='42501'; END IF;
 IF p_attribute IS NOT NULL AND NOT EXISTS(SELECT 1 FROM public.mart_attribute WHERE attribute_id=p_attribute AND mart_id=p_mart) THEN RAISE EXCEPTION 'Атрибут другой витрины' USING ERRCODE='22023'; END IF;
 INSERT INTO public.dq_rule(mart_id,rule_name,check_type,description,frequency,is_critical,attribute_id) VALUES(p_mart,p_name,p_type,p_description,p_frequency,p_critical,p_attribute);
END; $$;
REVOKE EXECUTE ON ALL ROUTINES IN SCHEMA public FROM PUBLIC;
GRANT SELECT ON public.skd_catalog,public.skd_quality_result TO skd_owner,skd_developer,skd_user;
GRANT SELECT ON public.skd_my_notification,public.skd_glossary TO skd_owner,skd_developer,skd_user,skd_security,skd_admin;
GRANT UPDATE(is_read) ON public.skd_my_notification TO skd_owner,skd_developer,skd_user,skd_security,skd_admin;
GRANT SELECT ON public.skd_my_request TO skd_owner,skd_developer,skd_user,skd_security,skd_admin;
GRANT SELECT ON public.skd_my_access TO skd_user,skd_admin;
GRANT SELECT ON public.skd_audit,public.skd_accounts TO skd_admin;
GRANT EXECUTE ON FUNCTION public.skd_actor(),public.skd_role(),public.skd_can_view_mart(integer) TO skd_owner,skd_developer,skd_user,skd_security,skd_admin;
GRANT EXECUTE ON FUNCTION public.calculate_quality_score(integer) TO skd_owner,skd_developer,skd_user;
GRANT EXECUTE ON PROCEDURE public.register_dq_result(integer,bigint,bigint),public.create_dq_rule(integer,text,text,text,text,boolean,integer) TO skd_developer;
GRANT EXECUTE ON PROCEDURE public.update_dq_rule(integer,numeric,integer) TO skd_owner;
COMMIT;
