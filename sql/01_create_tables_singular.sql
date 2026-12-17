-- ПР №6. PostgreSQL. Выполнять на пустой базе data_catalog.
BEGIN;
CREATE TABLE role (
 role_id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 role_name varchar(50) NOT NULL UNIQUE CHECK (role_name IN ('Владелец данных','Разработчик','Пользователь','Специалист ИБ','Администратор'))
);
CREATE TABLE app_user (
 user_id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 login varchar(100) NOT NULL UNIQUE, full_name varchar(200) NOT NULL,
 department varchar(200) NOT NULL, is_active boolean NOT NULL DEFAULT true,
 role_id integer NOT NULL REFERENCES role ON DELETE RESTRICT ON UPDATE RESTRICT
);
CREATE TABLE data_mart (
 mart_id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 mart_name varchar(200) NOT NULL, source varchar(200) NOT NULL, schema_name varchar(128) NOT NULL,
 refresh_frequency varchar(100) NOT NULL, size_bytes bigint CHECK (size_bytes >= 0),
 description text, purpose text, key_metrics text,
 status varchar(30) NOT NULL DEFAULT 'Разработка' CHECK (status IN ('Разработка','Тестирование','Опубликована','Архив')),
 is_restricted boolean NOT NULL DEFAULT false,
 owner_id integer REFERENCES app_user ON DELETE RESTRICT ON UPDATE RESTRICT,
 developer_id integer NOT NULL REFERENCES app_user ON DELETE RESTRICT ON UPDATE RESTRICT,
 CHECK (status <> 'Опубликована' OR owner_id IS NOT NULL)
);
CREATE TABLE mart_attribute (
 attribute_id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 attribute_name varchar(128) NOT NULL, data_type varchar(100) NOT NULL, description text,
 mart_id integer NOT NULL REFERENCES data_mart ON DELETE RESTRICT ON UPDATE RESTRICT,
 UNIQUE (mart_id, attribute_name)
);
CREATE TABLE glossary_term (
 term_id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 term_name varchar(200) NOT NULL UNIQUE, definition text NOT NULL
);
CREATE TABLE term_synonym (
 term_id integer REFERENCES glossary_term ON DELETE CASCADE ON UPDATE RESTRICT,
 synonym varchar(200), PRIMARY KEY (term_id,synonym)
);
CREATE TABLE term_tag (
 term_id integer REFERENCES glossary_term ON DELETE CASCADE ON UPDATE RESTRICT,
 tag varchar(100), PRIMARY KEY (term_id,tag)
);
CREATE TABLE attribute_term (
 attribute_id integer REFERENCES mart_attribute ON DELETE CASCADE ON UPDATE RESTRICT,
 term_id integer REFERENCES glossary_term ON DELETE CASCADE ON UPDATE RESTRICT,
 PRIMARY KEY (attribute_id,term_id)
);
CREATE TABLE related_term (
 first_term_id integer REFERENCES glossary_term ON DELETE CASCADE ON UPDATE RESTRICT,
 second_term_id integer REFERENCES glossary_term ON DELETE CASCADE ON UPDATE RESTRICT,
 PRIMARY KEY (first_term_id,second_term_id), CHECK (first_term_id <> second_term_id)
);
CREATE TABLE dq_rule (
 rule_id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 rule_name varchar(200) NOT NULL, check_type varchar(100) NOT NULL, description text,
 error_threshold numeric NOT NULL DEFAULT 0 CHECK (error_threshold BETWEEN 0 AND 100),
 weight integer NOT NULL DEFAULT 1 CHECK (weight BETWEEN 1 AND 10),
 frequency varchar(100) NOT NULL, is_critical boolean NOT NULL DEFAULT false,
 mart_id integer NOT NULL REFERENCES data_mart ON DELETE RESTRICT ON UPDATE RESTRICT,
 attribute_id integer REFERENCES mart_attribute ON DELETE RESTRICT ON UPDATE RESTRICT
);
CREATE TABLE dq_result (
 result_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 checked_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
 checked_count bigint NOT NULL CHECK (checked_count > 0),
 error_count bigint NOT NULL CHECK (error_count >= 0 AND error_count <= checked_count),
 error_rate numeric NOT NULL CHECK (error_rate BETWEEN 0 AND 100),
 threshold_snapshot numeric NOT NULL CHECK (threshold_snapshot BETWEEN 0 AND 100),
 status varchar(20) NOT NULL CHECK (status IN ('Пройдена','Не пройдена')),
 score integer NOT NULL CHECK (score IN (0,1)),
 rule_id integer NOT NULL REFERENCES dq_rule ON DELETE RESTRICT ON UPDATE RESTRICT,
 CHECK ((status = 'Пройдена' AND score = 1) OR (status = 'Не пройдена' AND score = 0))
);
CREATE TABLE access_request (
 request_id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
 business_justification text NOT NULL CHECK (business_justification ~ '[^[:space:]]'),
 status varchar(40) NOT NULL DEFAULT 'На согласовании владельцем' CHECK (status IN ('На согласовании владельцем','На согласовании ИБ','Одобрена','Отклонена')),
 requester_id integer NOT NULL REFERENCES app_user ON DELETE RESTRICT ON UPDATE RESTRICT,
 mart_id integer NOT NULL REFERENCES data_mart ON DELETE RESTRICT ON UPDATE RESTRICT
);
CREATE TABLE approval (
 approval_id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 stage varchar(30) NOT NULL CHECK (stage IN ('Владелец','Специалист ИБ')),
 decision varchar(20) NOT NULL CHECK (decision IN ('Одобрено','Отклонено')),
 comment text, decided_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
 request_id integer NOT NULL REFERENCES access_request ON DELETE RESTRICT ON UPDATE RESTRICT,
 approver_id integer NOT NULL REFERENCES app_user ON DELETE RESTRICT ON UPDATE RESTRICT,
 UNIQUE (request_id,stage),
 CHECK (decision <> 'Отклонено' OR (comment IS NOT NULL AND comment ~ '[^[:space:]]'))
);
CREATE TABLE granted_access (
 access_id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 granted_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP, revoked_at timestamptz,
 request_id integer NOT NULL UNIQUE REFERENCES access_request ON DELETE RESTRICT ON UPDATE RESTRICT,
 CHECK (revoked_at IS NULL OR revoked_at >= granted_at)
);
CREATE TABLE audit_log (
 audit_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 object_type varchar(30) NOT NULL CHECK (object_type IN ('Витрина','DQ-правило')),
 object_id integer NOT NULL, old_value text, new_value text,
 changed_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
 author_id integer NOT NULL REFERENCES app_user ON DELETE RESTRICT ON UPDATE RESTRICT
);
CREATE TABLE notification (
 notification_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 content text NOT NULL, created_at timestamptz NOT NULL DEFAULT CURRENT_TIMESTAMP,
 is_read boolean NOT NULL DEFAULT false,
 recipient_id integer NOT NULL REFERENCES app_user ON DELETE RESTRICT ON UPDATE RESTRICT
);
COMMIT;
