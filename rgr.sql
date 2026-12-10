--
-- PostgreSQL database dump
--

-- Dumped from database version 14.20 (Homebrew)
-- Dumped by pg_dump version 17.0

-- Started on 2026-12-10 23:27:35 +07

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- TOC entry 8 (class 2615 OID 107483)
-- Name: app; Type: SCHEMA; Schema: -; Owner: app_owner
--

CREATE SCHEMA app;


ALTER SCHEMA app OWNER TO app_owner;

--
-- TOC entry 4182 (class 0 OID 0)
-- Dependencies: 8
-- Name: SCHEMA app; Type: COMMENT; Schema: -; Owner: app_owner
--

COMMENT ON SCHEMA app IS 'бизнес-данные туристического агентства';


--
-- TOC entry 7 (class 2615 OID 107485)
-- Name: audit; Type: SCHEMA; Schema: -; Owner: security_admin
--

CREATE SCHEMA audit;


ALTER SCHEMA audit OWNER TO security_admin;

--
-- TOC entry 4184 (class 0 OID 0)
-- Dependencies: 7
-- Name: SCHEMA audit; Type: COMMENT; Schema: -; Owner: security_admin
--

COMMENT ON SCHEMA audit IS 'журналы аудита: подключения, изменения чувствительных данных';


--
-- TOC entry 10 (class 2615 OID 2200)
-- Name: public; Type: SCHEMA; Schema: -; Owner: user
--

-- *not* creating schema, since initdb creates it


ALTER SCHEMA public OWNER TO "user";

--
-- TOC entry 9 (class 2615 OID 107484)
-- Name: ref; Type: SCHEMA; Schema: -; Owner: app_owner
--

CREATE SCHEMA ref;


ALTER SCHEMA ref OWNER TO app_owner;

--
-- TOC entry 4187 (class 0 OID 0)
-- Dependencies: 9
-- Name: SCHEMA ref; Type: COMMENT; Schema: -; Owner: app_owner
--

COMMENT ON SCHEMA ref IS 'справочные данные (общедоступные/внутренние)';


--
-- TOC entry 11 (class 2615 OID 107486)
-- Name: stg; Type: SCHEMA; Schema: -; Owner: app_owner
--

CREATE SCHEMA stg;


ALTER SCHEMA stg OWNER TO app_owner;

--
-- TOC entry 4189 (class 0 OID 0)
-- Dependencies: 11
-- Name: SCHEMA stg; Type: COMMENT; Schema: -; Owner: app_owner
--

COMMENT ON SCHEMA stg IS 'промежуточные (staging) таблицы для импорта/выгрузки';


--
-- TOC entry 2 (class 3079 OID 114787)
-- Name: dblink; Type: EXTENSION; Schema: -; Owner: -
--

CREATE EXTENSION IF NOT EXISTS dblink WITH SCHEMA audit;


--
-- TOC entry 4191 (class 0 OID 0)
-- Dependencies: 2
-- Name: EXTENSION dblink; Type: COMMENT; Schema: -; Owner: 
--

COMMENT ON EXTENSION dblink IS 'connect to other PostgreSQL databases from within a database';


--
-- TOC entry 3 (class 3079 OID 107446)
-- Name: pgcrypto; Type: EXTENSION; Schema: -; Owner: -
--

CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA public;


--
-- TOC entry 4192 (class 0 OID 0)
-- Dependencies: 3
-- Name: EXTENSION pgcrypto; Type: COMMENT; Schema: -; Owner: 
--

COMMENT ON EXTENSION pgcrypto IS 'cryptographic functions';


--
-- TOC entry 363 (class 1255 OID 147586)
-- Name: fn_cancel_booking(integer, text); Type: FUNCTION; Schema: app; Owner: app_owner
--

CREATE FUNCTION app.fn_cancel_booking(p_booking_id integer, p_reason text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'app', 'ref', 'audit', 'pg_temp'
    AS $$
DECLARE
    v_cancel_status smallint;
    v_params jsonb := jsonb_build_object('booking_id', p_booking_id, 'reason', p_reason);
BEGIN
    IF p_reason IS NULL OR trim(p_reason) = '' THEN
        PERFORM audit.fn_log_function_call('app.fn_cancel_booking', current_user, v_params, false, 'Не указана причина отмены');
        RAISE EXCEPTION 'Причина отмены обязательна';
    END IF;

    SELECT status_id INTO v_cancel_status FROM ref.booking_statuses WHERE status_code = 'CANCELLED';
    UPDATE app.bookings
    SET status_id = COALESCE(v_cancel_status, status_id),
        cancellation_reason = p_reason
    WHERE booking_id = p_booking_id;

    IF NOT FOUND THEN
        PERFORM audit.fn_log_function_call('app.fn_cancel_booking', current_user, v_params, false, 'Бронь не найдена');
        RAISE EXCEPTION 'Бронирование % не найдено', p_booking_id;
    END IF;

    PERFORM audit.fn_log_function_call('app.fn_cancel_booking', current_user, v_params, true, NULL);
END;
$$;


ALTER FUNCTION app.fn_cancel_booking(p_booking_id integer, p_reason text) OWNER TO app_owner;

--
-- TOC entry 322 (class 1255 OID 114836)
-- Name: fn_cancel_booking(integer, character varying); Type: FUNCTION; Schema: app; Owner: app_owner
--

CREATE FUNCTION app.fn_cancel_booking(p_booking_id integer, p_reason character varying) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'app', 'ref', 'audit', 'public'
    AS $$
DECLARE
    v_status_code VARCHAR(20);
    v_cancelled_id SMALLINT;
    v_params JSONB;
BEGIN
    v_params := jsonb_build_object('booking_id', p_booking_id, 'reason', p_reason);

    IF p_reason IS NULL OR length(trim(p_reason)) = 0 THEN
        RAISE EXCEPTION 'Причина отмены обязательна и не может быть пустой';
    END IF;

    SELECT s.status_code INTO v_status_code
    FROM app.bookings b JOIN ref.booking_statuses s ON s.status_id = b.status_id
    WHERE b.booking_id = p_booking_id;

    IF v_status_code IS NULL THEN
        RAISE EXCEPTION 'Бронь № % не найдена', p_booking_id;
    END IF;

    IF v_status_code IN ('CANCELLED','COMPLETED') THEN
        RAISE EXCEPTION 'Бронь № % уже в статусе %, отмена невозможна', p_booking_id, v_status_code;
    END IF;

    SELECT status_id INTO v_cancelled_id FROM ref.booking_statuses WHERE status_code = 'CANCELLED';

    UPDATE app.bookings
    SET status_id = v_cancelled_id, cancellation_reason = p_reason
    WHERE booking_id = p_booking_id;

    PERFORM audit.fn_log_function_call('fn_cancel_booking', session_user, v_params, true, NULL);
EXCEPTION WHEN OTHERS THEN
    PERFORM audit.fn_log_function_call('fn_cancel_booking', session_user, v_params, false, SQLERRM);
    RAISE;
END;
$$;


ALTER FUNCTION app.fn_cancel_booking(p_booking_id integer, p_reason character varying) OWNER TO app_owner;

--
-- TOC entry 4194 (class 0 OID 0)
-- Dependencies: 322
-- Name: FUNCTION fn_cancel_booking(p_booking_id integer, p_reason character varying); Type: COMMENT; Schema: app; Owner: app_owner
--

COMMENT ON FUNCTION app.fn_cancel_booking(p_booking_id integer, p_reason character varying) IS 'Отмена брони с контролем допустимых переходов статуса; SECURITY DEFINER, логируется в audit.function_calls';


--
-- TOC entry 332 (class 1255 OID 107780)
-- Name: fn_decrypt_pii(bytea, text); Type: FUNCTION; Schema: app; Owner: security_admin
--

CREATE FUNCTION app.fn_decrypt_pii(p_cipher bytea, p_key text) RETURNS text
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'app', 'public', 'pg_temp'
    AS $$
    SELECT pgp_sym_decrypt(p_cipher, p_key);
$$;


ALTER FUNCTION app.fn_decrypt_pii(p_cipher bytea, p_key text) OWNER TO security_admin;

--
-- TOC entry 331 (class 1255 OID 107779)
-- Name: fn_encrypt_pii(text, text); Type: FUNCTION; Schema: app; Owner: security_admin
--

CREATE FUNCTION app.fn_encrypt_pii(p_plain text, p_key text) RETURNS bytea
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'app', 'public', 'pg_temp'
    AS $$
    SELECT pgp_sym_encrypt(p_plain, p_key);
$$;


ALTER FUNCTION app.fn_encrypt_pii(p_plain text, p_key text) OWNER TO security_admin;

--
-- TOC entry 334 (class 1255 OID 114835)
-- Name: fn_register_partner(character varying, character varying, character varying, character varying, character); Type: FUNCTION; Schema: app; Owner: app_owner
--

CREATE FUNCTION app.fn_register_partner(p_partner_name character varying, p_partner_type character varying, p_inn character varying, p_contact_email character varying, p_country_iso character) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'app', 'ref', 'audit', 'public'
    AS $_$
DECLARE
    v_country_id SMALLINT;
    v_partner_id INTEGER;
    v_params     JSONB;
BEGIN
    v_params := jsonb_build_object('partner_name', p_partner_name, 'partner_type', p_partner_type,
                                    'inn', p_inn, 'contact_email', p_contact_email, 'country_iso', p_country_iso);

    IF p_partner_name IS NULL OR length(trim(p_partner_name)) = 0 THEN
        RAISE EXCEPTION 'Название партнёра не может быть пустым';
    END IF;

    IF p_partner_type NOT IN ('tour_operator','hotel','carrier','insurance','other') THEN
        RAISE EXCEPTION 'Недопустимый тип партнёра: "%". Допустимо: tour_operator, hotel, carrier, insurance, other', p_partner_type;
    END IF;

    IF p_inn !~ '^[0-9]{10,12}$' THEN
        RAISE EXCEPTION 'ИНН должен состоять из 10-12 цифр, получено: "%"', p_inn;
    END IF;

    SELECT country_id INTO v_country_id FROM ref.countries WHERE iso_code = p_country_iso;
    IF v_country_id IS NULL THEN
        RAISE EXCEPTION 'Страна с кодом "%" не найдена в справочнике ref.countries', p_country_iso;
    END IF;

    INSERT INTO app.partners(partner_name, partner_type, inn, contact_email, country_id)
    VALUES (p_partner_name, p_partner_type, p_inn, p_contact_email, v_country_id)
    RETURNING partner_id INTO v_partner_id;

    PERFORM audit.fn_log_function_call('fn_register_partner', session_user, v_params, true, NULL);
    RETURN v_partner_id;
EXCEPTION WHEN OTHERS THEN
    PERFORM audit.fn_log_function_call('fn_register_partner', session_user, v_params, false, SQLERRM);
    RAISE;
END;
$_$;


ALTER FUNCTION app.fn_register_partner(p_partner_name character varying, p_partner_type character varying, p_inn character varying, p_contact_email character varying, p_country_iso character) OWNER TO app_owner;

--
-- TOC entry 4198 (class 0 OID 0)
-- Dependencies: 334
-- Name: FUNCTION fn_register_partner(p_partner_name character varying, p_partner_type character varying, p_inn character varying, p_contact_email character varying, p_country_iso character); Type: COMMENT; Schema: app; Owner: app_owner
--

COMMENT ON FUNCTION app.fn_register_partner(p_partner_name character varying, p_partner_type character varying, p_inn character varying, p_contact_email character varying, p_country_iso character) IS 'Регистрация нового партнёра с валидацией ИНН, типа и страны; SECURITY DEFINER, логируется в audit.function_calls';


--
-- TOC entry 365 (class 1255 OID 147585)
-- Name: fn_register_partner(character varying, character varying, character varying, character varying, smallint, integer); Type: FUNCTION; Schema: app; Owner: app_owner
--

CREATE FUNCTION app.fn_register_partner(p_name character varying, p_type character varying, p_inn character varying, p_email character varying, p_country_id smallint, p_segment_id integer DEFAULT 1) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'app', 'ref', 'audit', 'pg_temp'
    AS $_$
DECLARE
    v_id integer;
    v_params jsonb := jsonb_build_object('name', p_name, 'type', p_type, 'inn', p_inn, 'segment_id', p_segment_id);
BEGIN
    IF p_inn !~ '^[0-9]{10,12}$' THEN
        PERFORM audit.fn_log_function_call('app.fn_register_partner', current_user, v_params, false, 'Некорректный формат ИНН');
        RAISE EXCEPTION 'Некорректный формат ИНН: %', p_inn;
    END IF;

    INSERT INTO app.partners (partner_name, partner_type, inn, contact_email, country_id, segment_id)
    VALUES (p_name, p_type, p_inn, p_email, p_country_id, p_segment_id)
    RETURNING partner_id INTO v_id;

    PERFORM audit.fn_log_function_call('app.fn_register_partner', current_user, v_params, true, NULL);
    RETURN v_id;
END;
$_$;


ALTER FUNCTION app.fn_register_partner(p_name character varying, p_type character varying, p_inn character varying, p_email character varying, p_country_id smallint, p_segment_id integer) OWNER TO app_owner;

--
-- TOC entry 366 (class 1255 OID 147587)
-- Name: fn_register_payment(integer, smallint, numeric, character); Type: FUNCTION; Schema: app; Owner: app_owner
--

CREATE FUNCTION app.fn_register_payment(p_booking_id integer, p_method_id smallint, p_amount numeric, p_card_last4 character DEFAULT NULL::bpchar) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'app', 'ref', 'audit', 'pg_temp'
    AS $$
DECLARE
    v_pay_id integer;
    v_seg integer;
    v_params jsonb := jsonb_build_object('booking_id', p_booking_id, 'amount', p_amount);
BEGIN
    IF p_amount <= 0 THEN
        PERFORM audit.fn_log_function_call('app.fn_register_payment', current_user, v_params, false, 'Сумма платежа <= 0');
        RAISE EXCEPTION 'Сумма платежа должна быть положительной';
    END IF;

    SELECT segment_id INTO v_seg FROM app.bookings WHERE booking_id = p_booking_id;
    IF v_seg IS NULL THEN
        PERFORM audit.fn_log_function_call('app.fn_register_payment', current_user, v_params, false, 'Бронь не найдена');
        RAISE EXCEPTION 'Бронь % не найдена', p_booking_id;
    END IF;

    INSERT INTO app.payments (booking_id, method_id, amount, card_last4, status, segment_id)
    VALUES (p_booking_id, p_method_id, p_amount, p_card_last4, 'completed', v_seg)
    RETURNING payment_id INTO v_pay_id;

    PERFORM audit.fn_log_function_call('app.fn_register_payment', current_user, v_params, true, NULL);
    RETURN v_pay_id;
END;
$$;


ALTER FUNCTION app.fn_register_payment(p_booking_id integer, p_method_id smallint, p_amount numeric, p_card_last4 character) OWNER TO app_owner;

--
-- TOC entry 335 (class 1255 OID 114837)
-- Name: fn_register_payment(integer, character varying, numeric, character); Type: FUNCTION; Schema: app; Owner: app_owner
--

CREATE FUNCTION app.fn_register_payment(p_booking_id integer, p_method_code character varying, p_amount numeric, p_card_last4 character DEFAULT NULL::bpchar) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'app', 'ref', 'audit', 'public'
    AS $$
DECLARE
    v_method_id  SMALLINT;
    v_remaining  NUMERIC(10,2);
    v_payment_id INTEGER;
    v_paid_status_id SMALLINT;
    v_params     JSONB;
BEGIN
    v_params := jsonb_build_object('booking_id', p_booking_id, 'method_code', p_method_code,
                                    'amount', p_amount, 'card_last4', p_card_last4);

    IF p_amount IS NULL OR p_amount <= 0 THEN
        RAISE EXCEPTION 'Сумма платежа должна быть положительной, получено: %', p_amount;
    END IF;

    SELECT method_id INTO v_method_id FROM ref.payment_methods WHERE method_code = p_method_code;
    IF v_method_id IS NULL THEN
        RAISE EXCEPTION 'Неизвестный способ оплаты: "%"', p_method_code;
    END IF;

    SELECT (b.total_amount - b.discount_amount) - COALESCE(SUM(p.amount), 0)
      INTO v_remaining
    FROM app.bookings b
    LEFT JOIN app.payments p ON p.booking_id = b.booking_id
    WHERE b.booking_id = p_booking_id
    GROUP BY b.booking_id, b.total_amount, b.discount_amount;

    IF v_remaining IS NULL THEN
        RAISE EXCEPTION 'Бронь № % не найдена', p_booking_id;
    END IF;

    IF p_amount > v_remaining THEN
        RAISE EXCEPTION 'Сумма платежа (%) превышает остаток к оплате (%) по брони № %', p_amount, v_remaining, p_booking_id;
    END IF;

    INSERT INTO app.payments(booking_id, method_id, amount, card_last4, status)
    VALUES (p_booking_id, v_method_id, p_amount, p_card_last4, 'completed')
    RETURNING payment_id INTO v_payment_id;

    IF p_amount = v_remaining THEN
        SELECT status_id INTO v_paid_status_id FROM ref.booking_statuses WHERE status_code = 'PAID';
        UPDATE app.bookings SET status_id = v_paid_status_id WHERE booking_id = p_booking_id;
    END IF;

    PERFORM audit.fn_log_function_call('fn_register_payment', session_user, v_params, true, NULL);
    RETURN v_payment_id;
EXCEPTION WHEN OTHERS THEN
    PERFORM audit.fn_log_function_call('fn_register_payment', session_user, v_params, false, SQLERRM);
    RAISE;
END;
$$;


ALTER FUNCTION app.fn_register_payment(p_booking_id integer, p_method_code character varying, p_amount numeric, p_card_last4 character) OWNER TO app_owner;

--
-- TOC entry 4202 (class 0 OID 0)
-- Dependencies: 335
-- Name: FUNCTION fn_register_payment(p_booking_id integer, p_method_code character varying, p_amount numeric, p_card_last4 character); Type: COMMENT; Schema: app; Owner: app_owner
--

COMMENT ON FUNCTION app.fn_register_payment(p_booking_id integer, p_method_code character varying, p_amount numeric, p_card_last4 character) IS 'Регистрация платежа по брони с контролем остатка к оплате; SECURITY DEFINER, логируется в audit.function_calls';


--
-- TOC entry 321 (class 1255 OID 122998)
-- Name: fn_trg_check_dates(); Type: FUNCTION; Schema: app; Owner: app_owner
--

CREATE FUNCTION app.fn_trg_check_dates() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    IF NEW.departure_date < NEW.arrival_date THEN
        RAISE EXCEPTION 'Дата убытия (%) не может быть раньше даты прибытия (%)', NEW.departure_date, NEW.arrival_date;
    END IF;
    RETURN NEW;
END;
$$;


ALTER FUNCTION app.fn_trg_check_dates() OWNER TO app_owner;

--
-- TOC entry 327 (class 1255 OID 131236)
-- Name: rls_segment_allowed(integer); Type: FUNCTION; Schema: app; Owner: postgres
--

CREATE FUNCTION app.rls_segment_allowed(p_segment_id integer) RETURNS boolean
    LANGUAGE sql STABLE
    AS $$
    SELECT
        current_user = 'auditor'
        OR (
            NULLIF(current_setting('app.segment_id', true), '') IS NOT NULL
            AND p_segment_id = current_setting('app.segment_id', true)::integer
        )
        OR (
            NULLIF(current_setting('app.segment_id', true), '') IS NULL
            AND EXISTS (
                SELECT 1
                FROM ref.role_segment rs
                WHERE rs.role_name = current_user
                  AND rs.segment_id = p_segment_id
            )
        );
$$;


ALTER FUNCTION app.rls_segment_allowed(p_segment_id integer) OWNER TO postgres;

--
-- TOC entry 364 (class 1255 OID 131269)
-- Name: set_session_ctx(integer, text); Type: FUNCTION; Schema: app; Owner: postgres
--

CREATE FUNCTION app.set_session_ctx(p_segment_id integer, p_actor_id text DEFAULT NULL::text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'app', 'ref', 'pg_temp'
    AS $$
DECLARE
    v_caller name := session_user;
BEGIN
    IF NOT EXISTS (SELECT 1 FROM ref.segment WHERE segment_id = p_segment_id) THEN
        RAISE EXCEPTION 'Сегмент % не существует', p_segment_id;
    END IF;

    IF v_caller <> 'auditor' AND NOT EXISTS (
        SELECT 1 FROM ref.role_segment WHERE role_name = v_caller AND segment_id = p_segment_id
    ) THEN
        RAISE EXCEPTION 'Роли % запрещён доступ к сегменту %', v_caller, p_segment_id;
    END IF;

    PERFORM set_config('app.segment_id', p_segment_id::text, true);
    IF p_actor_id IS NOT NULL THEN
        PERFORM set_config('app.actor_id', p_actor_id, true);
    END IF;
END;
$$;


ALTER FUNCTION app.set_session_ctx(p_segment_id integer, p_actor_id text) OWNER TO postgres;

--
-- TOC entry 368 (class 1255 OID 147576)
-- Name: backup_audit_logs(integer); Type: FUNCTION; Schema: audit; Owner: postgres
--

CREATE FUNCTION audit.backup_audit_logs(days_interval integer) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'audit', 'public', 'pg_temp'
    AS $$
DECLARE
    v_moved_count integer;
BEGIN
    IF days_interval IS NULL OR days_interval < 0 THEN
        RAISE EXCEPTION 'Интервал хранения должен быть неотрицательным целым числом';
    END IF;

    WITH moved_rows AS (
        DELETE FROM audit.row_change_log
        WHERE changed_at < now() - make_interval(days => days_interval)
        RETURNING change_id, changed_at, table_schema, table_name, operation,
                  record_pk, segment_id, changed_by, old_data, new_data
    )
    INSERT INTO audit.row_change_log_archive (
        change_id, changed_at, table_schema, table_name, operation,
        record_pk, segment_id, changed_by, old_data, new_data
    )
    SELECT change_id, changed_at, table_schema, table_name, operation,
           record_pk, segment_id, changed_by, old_data, new_data
    FROM moved_rows;

    GET DIAGNOSTICS v_moved_count = ROW_COUNT;
    RETURN v_moved_count;
END;
$$;


ALTER FUNCTION audit.backup_audit_logs(days_interval integer) OWNER TO postgres;

--
-- TOC entry 4207 (class 0 OID 0)
-- Dependencies: 368
-- Name: FUNCTION backup_audit_logs(days_interval integer); Type: COMMENT; Schema: audit; Owner: postgres
--

COMMENT ON FUNCTION audit.backup_audit_logs(days_interval integer) IS 'Переносит записи аудита старше days_interval дней в audit.row_change_log_archive с удалением из основного журнала';


--
-- TOC entry 320 (class 1255 OID 114834)
-- Name: fn_log_function_call(character varying, name, jsonb, boolean, character varying); Type: FUNCTION; Schema: audit; Owner: security_admin
--

CREATE FUNCTION audit.fn_log_function_call(p_function_name character varying, p_caller_role name, p_input_params jsonb, p_success boolean, p_error_message character varying DEFAULT NULL::character varying) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'audit', 'public'
    AS $$
DECLARE
    v_conn TEXT := 'host=127.0.0.1 port=5432 dbname=travel_agency user=svc_audit_logger password=SvcAuditLogger_2026!';
BEGIN
    PERFORM dblink_exec(v_conn, format(
        'INSERT INTO audit.function_calls(function_name, caller_role, input_params, success, error_message) VALUES (%L, %L, %L::jsonb, %L, %L)',
        p_function_name, p_caller_role, p_input_params, p_success, p_error_message
    ));
EXCEPTION WHEN OTHERS THEN
    -- если по какой-то причине независимое соединение недоступно,
    -- логирование не должно ронять саму бизнес-операцию — пишем
    -- предупреждение в журнал сервера и продолжаем
    RAISE WARNING 'audit.fn_log_function_call: не удалось записать лог через dblink: %', SQLERRM;
END;
$$;


ALTER FUNCTION audit.fn_log_function_call(p_function_name character varying, p_caller_role name, p_input_params jsonb, p_success boolean, p_error_message character varying) OWNER TO security_admin;

--
-- TOC entry 361 (class 1255 OID 107765)
-- Name: fn_log_login(); Type: FUNCTION; Schema: audit; Owner: security_admin
--

CREATE FUNCTION audit.fn_log_login() RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'audit', 'pg_temp'
    AS $$
BEGIN
    INSERT INTO audit.login_log (username, client_ip, application)
    VALUES (session_user, inet_client_addr(), current_setting('application_name', true));
END;
$$;


ALTER FUNCTION audit.fn_log_login() OWNER TO security_admin;

--
-- TOC entry 350 (class 1255 OID 107776)
-- Name: fn_trg_log_data_change(); Type: FUNCTION; Schema: audit; Owner: security_admin
--

CREATE FUNCTION audit.fn_trg_log_data_change() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'app', 'public'
    AS $$
DECLARE
    v_pk TEXT;
BEGIN
    IF TG_OP = 'DELETE' THEN
        v_pk := (row_to_json(OLD)->>TG_ARGV[0]);
    ELSE
        v_pk := (row_to_json(NEW)->>TG_ARGV[0]);
    END IF;

    INSERT INTO audit.data_change_log(table_name, operation, row_pk, changed_by)
    VALUES (TG_TABLE_SCHEMA || '.' || TG_TABLE_NAME, TG_OP, v_pk, session_user);

    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;
    RETURN NEW;
END;
$$;


ALTER FUNCTION audit.fn_trg_log_data_change() OWNER TO security_admin;

--
-- TOC entry 360 (class 1255 OID 147558)
-- Name: get_actor(); Type: FUNCTION; Schema: audit; Owner: postgres
--

CREATE FUNCTION audit.get_actor() RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'audit', 'app', 'public', 'pg_temp'
    AS $$
    SELECT COALESCE(NULLIF(current_setting('app.actor_id', true), ''), current_user::text);
$$;


ALTER FUNCTION audit.get_actor() OWNER TO postgres;

--
-- TOC entry 362 (class 1255 OID 147559)
-- Name: trg_audit_clients(); Type: FUNCTION; Schema: audit; Owner: postgres
--

CREATE FUNCTION audit.trg_audit_clients() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'audit', 'app', 'public', 'pg_temp'
    AS $_$
DECLARE
    v_old jsonb;
    v_new jsonb;
BEGIN
    v_old := jsonb_build_object(
        'client_id', OLD.client_id,
        'last_name', OLD.last_name,
        'first_name', OLD.first_name,
        'middle_name', OLD.middle_name,
        'birth_date', OLD.birth_date,
        'email', regexp_replace(COALESCE(OLD.email, ''), '(^.).*(@.*$)', '\1***\2'),
        'phone', regexp_replace(COALESCE(OLD.phone, ''), '(\+?[0-9]{1,2}[\s-]?[0-9]{3}).*([0-9]{2}$)', '\1-***-**\2'),
        'passport_hash', CASE
            WHEN OLD.passport_number_enc IS NOT NULL THEN substr(encode(digest(OLD.passport_number_enc, 'sha256'), 'hex'), 1, 12)
            ELSE NULL
        END,
        'loyalty_status', OLD.loyalty_status,
        'marketing_consent', OLD.marketing_consent,
        'segment_id', OLD.segment_id
    );

    IF TG_OP = 'UPDATE' THEN
        v_new := jsonb_build_object(
            'client_id', NEW.client_id,
            'last_name', NEW.last_name,
            'first_name', NEW.first_name,
            'middle_name', NEW.middle_name,
            'birth_date', NEW.birth_date,
            'email', regexp_replace(COALESCE(NEW.email, ''), '(^.).*(@.*$)', '\1***\2'),
            'phone', regexp_replace(COALESCE(NEW.phone, ''), '(\+?[0-9]{1,2}[\s-]?[0-9]{3}).*([0-9]{2}$)', '\1-***-**\2'),
            'passport_hash', CASE
                WHEN NEW.passport_number_enc IS NOT NULL THEN substr(encode(digest(NEW.passport_number_enc, 'sha256'), 'hex'), 1, 12)
                ELSE NULL
            END,
            'loyalty_status', NEW.loyalty_status,
            'marketing_consent', NEW.marketing_consent,
            'segment_id', NEW.segment_id
        );
    ELSE
        v_new := NULL;
    END IF;

    INSERT INTO audit.row_change_log (
        table_schema, table_name, operation, record_pk, segment_id, changed_by, old_data, new_data
    ) VALUES (
        TG_TABLE_SCHEMA, TG_TABLE_NAME, TG_OP, OLD.client_id::text, OLD.segment_id, audit.get_actor(), v_old, v_new
    );
    RETURN NULL;
END;
$_$;


ALTER FUNCTION audit.trg_audit_clients() OWNER TO postgres;

--
-- TOC entry 367 (class 1255 OID 147561)
-- Name: trg_audit_payments(); Type: FUNCTION; Schema: audit; Owner: postgres
--

CREATE FUNCTION audit.trg_audit_payments() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'audit', 'app', 'public', 'pg_temp'
    AS $$
DECLARE
    v_old jsonb;
    v_new jsonb;
BEGIN
    v_old := jsonb_build_object(
        'payment_id', OLD.payment_id,
        'booking_id', OLD.booking_id,
        'method_id', OLD.method_id,
        'amount', OLD.amount,
        'currency', OLD.currency,
        'paid_at', OLD.paid_at,
        'card_last4', CASE WHEN OLD.card_last4 IS NOT NULL THEN '**' || right(OLD.card_last4, 2) ELSE NULL END,
        'transaction_ref', OLD.transaction_ref,
        'status', OLD.status,
        'refunded_amount', OLD.refunded_amount,
        'segment_id', OLD.segment_id
    );

    IF TG_OP = 'UPDATE' THEN
        v_new := jsonb_build_object(
            'payment_id', NEW.payment_id,
            'booking_id', NEW.booking_id,
            'method_id', NEW.method_id,
            'amount', NEW.amount,
            'currency', NEW.currency,
            'paid_at', NEW.paid_at,
            'card_last4', CASE WHEN NEW.card_last4 IS NOT NULL THEN '**' || right(NEW.card_last4, 2) ELSE NULL END,
            'transaction_ref', NEW.transaction_ref,
            'status', NEW.status,
            'refunded_amount', NEW.refunded_amount,
            'segment_id', NEW.segment_id
        );
    ELSE
        v_new := NULL;
    END IF;

    INSERT INTO audit.row_change_log (
        table_schema, table_name, operation, record_pk, segment_id, changed_by, old_data, new_data
    ) VALUES (
        TG_TABLE_SCHEMA, TG_TABLE_NAME, TG_OP, OLD.payment_id::text, OLD.segment_id, audit.get_actor(), v_old, v_new
    );
    RETURN NULL;
END;
$$;


ALTER FUNCTION audit.trg_audit_payments() OWNER TO postgres;

--
-- TOC entry 333 (class 1255 OID 147563)
-- Name: trg_audit_tours(); Type: FUNCTION; Schema: audit; Owner: postgres
--

CREATE FUNCTION audit.trg_audit_tours() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'audit', 'app', 'public', 'pg_temp'
    AS $$
DECLARE
    v_old jsonb;
    v_new jsonb;
BEGIN
    v_old := jsonb_build_object(
        'tour_id', OLD.tour_id,
        'title', OLD.title,
        'country_id', OLD.country_id,
        'type_id', OLD.type_id,
        'partner_id', OLD.partner_id,
        'price', OLD.price,
        'currency', OLD.currency,
        'duration_days', OLD.duration_days,
        'min_group_size', OLD.min_group_size,
        'max_group_size', OLD.max_group_size,
        'segment_id', OLD.segment_id
    );

    IF TG_OP = 'UPDATE' THEN
        v_new := jsonb_build_object(
            'tour_id', NEW.tour_id,
            'title', NEW.title,
            'country_id', NEW.country_id,
            'type_id', NEW.type_id,
            'partner_id', NEW.partner_id,
            'price', NEW.price,
            'currency', NEW.currency,
            'duration_days', NEW.duration_days,
            'min_group_size', NEW.min_group_size,
            'max_group_size', NEW.max_group_size,
            'segment_id', NEW.segment_id
        );
    ELSE
        v_new := NULL;
    END IF;

    INSERT INTO audit.row_change_log (
        table_schema, table_name, operation, record_pk, segment_id, changed_by, old_data, new_data
    ) VALUES (
        TG_TABLE_SCHEMA, TG_TABLE_NAME, TG_OP, OLD.tour_id::text, OLD.segment_id, audit.get_actor(), v_old, v_new
    );
    RETURN NULL;
END;
$$;


ALTER FUNCTION audit.trg_audit_tours() OWNER TO postgres;

SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- TOC entry 252 (class 1259 OID 122986)
-- Name: bench_check; Type: TABLE; Schema: app; Owner: app_owner
--

CREATE TABLE app.bench_check (
    id integer NOT NULL,
    arrival_date date NOT NULL,
    departure_date date NOT NULL,
    CONSTRAINT chk_bench_dates CHECK ((departure_date >= arrival_date))
);


ALTER TABLE app.bench_check OWNER TO app_owner;

--
-- TOC entry 251 (class 1259 OID 122985)
-- Name: bench_check_id_seq; Type: SEQUENCE; Schema: app; Owner: app_owner
--

ALTER TABLE app.bench_check ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME app.bench_check_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- TOC entry 254 (class 1259 OID 122993)
-- Name: bench_trigger; Type: TABLE; Schema: app; Owner: app_owner
--

CREATE TABLE app.bench_trigger (
    id integer NOT NULL,
    arrival_date date NOT NULL,
    departure_date date NOT NULL
);


ALTER TABLE app.bench_trigger OWNER TO app_owner;

--
-- TOC entry 253 (class 1259 OID 122992)
-- Name: bench_trigger_id_seq; Type: SEQUENCE; Schema: app; Owner: app_owner
--

ALTER TABLE app.bench_trigger ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME app.bench_trigger_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- TOC entry 237 (class 1259 OID 107690)
-- Name: booking_travelers; Type: TABLE; Schema: app; Owner: app_owner
--

CREATE TABLE app.booking_travelers (
    booking_id integer NOT NULL,
    client_id integer NOT NULL,
    segment_id integer DEFAULT 1 NOT NULL
);

ALTER TABLE ONLY app.booking_travelers FORCE ROW LEVEL SECURITY;


ALTER TABLE app.booking_travelers OWNER TO app_owner;

--
-- TOC entry 236 (class 1259 OID 107656)
-- Name: bookings; Type: TABLE; Schema: app; Owner: app_owner
--

CREATE TABLE app.bookings (
    booking_id integer NOT NULL,
    client_id integer NOT NULL,
    tour_id integer NOT NULL,
    employee_id integer NOT NULL,
    status_id smallint NOT NULL,
    booking_date date DEFAULT CURRENT_DATE NOT NULL,
    confirmed_at timestamp with time zone,
    num_travelers smallint DEFAULT 1 NOT NULL,
    total_amount numeric(10,2) NOT NULL,
    discount_amount numeric(10,2) DEFAULT 0 NOT NULL,
    currency character(3) DEFAULT 'RUB'::bpchar NOT NULL,
    special_requests text,
    cancellation_reason text,
    segment_id integer DEFAULT 1 NOT NULL,
    CONSTRAINT chk_bookings_amount CHECK ((total_amount >= (0)::numeric)),
    CONSTRAINT chk_bookings_discount CHECK (((discount_amount >= (0)::numeric) AND (discount_amount <= total_amount))),
    CONSTRAINT chk_bookings_travelers CHECK ((num_travelers > 0))
);

ALTER TABLE ONLY app.bookings FORCE ROW LEVEL SECURITY;


ALTER TABLE app.bookings OWNER TO app_owner;

--
-- TOC entry 235 (class 1259 OID 107655)
-- Name: bookings_booking_id_seq; Type: SEQUENCE; Schema: app; Owner: app_owner
--

ALTER TABLE app.bookings ALTER COLUMN booking_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME app.bookings_booking_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- TOC entry 226 (class 1259 OID 107546)
-- Name: clients; Type: TABLE; Schema: app; Owner: app_owner
--

CREATE TABLE app.clients (
    client_id integer NOT NULL,
    last_name character varying(50) NOT NULL,
    first_name character varying(50) NOT NULL,
    middle_name character varying(50),
    birth_date date,
    email character varying(120) NOT NULL,
    phone character varying(20),
    passport_number_enc bytea,
    passport_country integer,
    nationality character varying(50),
    loyalty_status character varying(30) DEFAULT 'Bronze'::character varying,
    marketing_consent boolean DEFAULT false,
    preferred_contact character varying(20) DEFAULT 'email'::character varying,
    created_at timestamp with time zone DEFAULT now(),
    segment_id integer DEFAULT 1 NOT NULL
);

ALTER TABLE ONLY app.clients FORCE ROW LEVEL SECURITY;


ALTER TABLE app.clients OWNER TO app_owner;

--
-- TOC entry 225 (class 1259 OID 107545)
-- Name: clients_client_id_seq; Type: SEQUENCE; Schema: app; Owner: app_owner
--

CREATE SEQUENCE app.clients_client_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE app.clients_client_id_seq OWNER TO app_owner;

--
-- TOC entry 4266 (class 0 OID 0)
-- Dependencies: 225
-- Name: clients_client_id_seq; Type: SEQUENCE OWNED BY; Schema: app; Owner: app_owner
--

ALTER SEQUENCE app.clients_client_id_seq OWNED BY app.clients.client_id;


--
-- TOC entry 230 (class 1259 OID 107585)
-- Name: contracts; Type: TABLE; Schema: app; Owner: app_owner
--

CREATE TABLE app.contracts (
    contract_id integer NOT NULL,
    partner_id integer NOT NULL,
    contract_no character varying(30) NOT NULL,
    signed_date date NOT NULL,
    valid_until date NOT NULL,
    currency character(3) DEFAULT 'RUB'::bpchar NOT NULL,
    commission_percent numeric(4,2) NOT NULL,
    payment_terms_days smallint DEFAULT 14 NOT NULL,
    auto_renewal boolean DEFAULT false NOT NULL,
    penalty_terms text,
    terms_summary text NOT NULL,
    segment_id integer DEFAULT 1 NOT NULL,
    CONSTRAINT chk_contracts_commission CHECK (((commission_percent >= (0)::numeric) AND (commission_percent <= (100)::numeric))),
    CONSTRAINT chk_contracts_dates CHECK ((valid_until > signed_date))
);

ALTER TABLE ONLY app.contracts FORCE ROW LEVEL SECURITY;


ALTER TABLE app.contracts OWNER TO app_owner;

--
-- TOC entry 4268 (class 0 OID 0)
-- Dependencies: 230
-- Name: TABLE contracts; Type: COMMENT; Schema: app; Owner: app_owner
--

COMMENT ON TABLE app.contracts IS 'партнёрские соглашения (коммерческие условия)';


--
-- TOC entry 229 (class 1259 OID 107584)
-- Name: contracts_contract_id_seq; Type: SEQUENCE; Schema: app; Owner: app_owner
--

ALTER TABLE app.contracts ALTER COLUMN contract_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME app.contracts_contract_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- TOC entry 224 (class 1259 OID 107535)
-- Name: employees; Type: TABLE; Schema: app; Owner: app_owner
--

CREATE TABLE app.employees (
    employee_id integer NOT NULL,
    last_name character varying(50) NOT NULL,
    first_name character varying(50) NOT NULL,
    middle_name character varying(50),
    "position" character varying(100) NOT NULL,
    department character varying(100) NOT NULL,
    hire_date date NOT NULL,
    termination_date date,
    email character varying(120) NOT NULL,
    phone character varying(20),
    birth_date date,
    login_role character varying(50)
);


ALTER TABLE app.employees OWNER TO app_owner;

--
-- TOC entry 223 (class 1259 OID 107534)
-- Name: employees_employee_id_seq; Type: SEQUENCE; Schema: app; Owner: app_owner
--

CREATE SEQUENCE app.employees_employee_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE app.employees_employee_id_seq OWNER TO app_owner;

--
-- TOC entry 4272 (class 0 OID 0)
-- Dependencies: 223
-- Name: employees_employee_id_seq; Type: SEQUENCE OWNED BY; Schema: app; Owner: app_owner
--

ALTER SEQUENCE app.employees_employee_id_seq OWNED BY app.employees.employee_id;


--
-- TOC entry 228 (class 1259 OID 107566)
-- Name: partners; Type: TABLE; Schema: app; Owner: app_owner
--

CREATE TABLE app.partners (
    partner_id integer NOT NULL,
    partner_name character varying(150) NOT NULL,
    partner_type character varying(30) NOT NULL,
    inn character varying(12) NOT NULL,
    contact_email character varying(120) NOT NULL,
    contact_phone character varying(20),
    website character varying(150),
    legal_address text,
    country_id smallint NOT NULL,
    partner_rating numeric(2,1),
    is_active boolean DEFAULT true NOT NULL,
    segment_id integer DEFAULT 1 NOT NULL,
    CONSTRAINT chk_partners_inn CHECK (((inn)::text ~ '^[0-9]{10,12}$'::text)),
    CONSTRAINT chk_partners_rating CHECK (((partner_rating IS NULL) OR ((partner_rating >= (0)::numeric) AND (partner_rating <= (5)::numeric)))),
    CONSTRAINT chk_partners_type CHECK (((partner_type)::text = ANY ((ARRAY['tour_operator'::character varying, 'hotel'::character varying, 'carrier'::character varying, 'insurance'::character varying, 'other'::character varying])::text[])))
);

ALTER TABLE ONLY app.partners FORCE ROW LEVEL SECURITY;


ALTER TABLE app.partners OWNER TO app_owner;

--
-- TOC entry 4274 (class 0 OID 0)
-- Dependencies: 228
-- Name: TABLE partners; Type: COMMENT; Schema: app; Owner: app_owner
--

COMMENT ON TABLE app.partners IS 'партнёры (туроператоры, отели, перевозчики)';


--
-- TOC entry 227 (class 1259 OID 107565)
-- Name: partners_partner_id_seq; Type: SEQUENCE; Schema: app; Owner: app_owner
--

ALTER TABLE app.partners ALTER COLUMN partner_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME app.partners_partner_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- TOC entry 239 (class 1259 OID 107706)
-- Name: payments; Type: TABLE; Schema: app; Owner: app_owner
--

CREATE TABLE app.payments (
    payment_id integer NOT NULL,
    booking_id integer NOT NULL,
    method_id smallint NOT NULL,
    amount numeric(10,2) NOT NULL,
    currency character(3) DEFAULT 'RUB'::bpchar NOT NULL,
    paid_at timestamp with time zone DEFAULT now() NOT NULL,
    card_last4 character(4),
    transaction_ref character varying(60),
    receipt_number character varying(30),
    status character varying(20) DEFAULT 'completed'::character varying NOT NULL,
    refunded_amount numeric(10,2) DEFAULT 0 NOT NULL,
    segment_id integer DEFAULT 1 NOT NULL,
    CONSTRAINT chk_payments_amount CHECK ((amount > (0)::numeric)),
    CONSTRAINT chk_payments_card_last4 CHECK (((card_last4 IS NULL) OR (card_last4 ~ '^[0-9]{4}$'::text))),
    CONSTRAINT chk_payments_refund CHECK (((refunded_amount >= (0)::numeric) AND (refunded_amount <= amount))),
    CONSTRAINT chk_payments_status CHECK (((status)::text = ANY ((ARRAY['pending'::character varying, 'completed'::character varying, 'refunded'::character varying, 'failed'::character varying])::text[])))
);

ALTER TABLE ONLY app.payments FORCE ROW LEVEL SECURITY;


ALTER TABLE app.payments OWNER TO app_owner;

--
-- TOC entry 238 (class 1259 OID 107705)
-- Name: payments_payment_id_seq; Type: SEQUENCE; Schema: app; Owner: app_owner
--

ALTER TABLE app.payments ALTER COLUMN payment_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME app.payments_payment_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- TOC entry 234 (class 1259 OID 107638)
-- Name: routes; Type: TABLE; Schema: app; Owner: app_owner
--

CREATE TABLE app.routes (
    route_id integer NOT NULL,
    tour_id integer NOT NULL,
    sequence_no smallint NOT NULL,
    location_name character varying(120) NOT NULL,
    transport_type character varying(20) DEFAULT 'bus'::character varying NOT NULL,
    distance_km numeric(7,1),
    accommodation_name character varying(150),
    arrival_date date NOT NULL,
    departure_date date NOT NULL,
    notes text,
    segment_id integer DEFAULT 1 NOT NULL,
    CONSTRAINT chk_routes_dates CHECK ((departure_date >= arrival_date)),
    CONSTRAINT chk_routes_transport CHECK (((transport_type)::text = ANY ((ARRAY['bus'::character varying, 'plane'::character varying, 'train'::character varying, 'ferry'::character varying, 'car'::character varying])::text[])))
);

ALTER TABLE ONLY app.routes FORCE ROW LEVEL SECURITY;


ALTER TABLE app.routes OWNER TO app_owner;

--
-- TOC entry 233 (class 1259 OID 107637)
-- Name: routes_route_id_seq; Type: SEQUENCE; Schema: app; Owner: app_owner
--

ALTER TABLE app.routes ALTER COLUMN route_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME app.routes_route_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- TOC entry 232 (class 1259 OID 107605)
-- Name: tours; Type: TABLE; Schema: app; Owner: app_owner
--

CREATE TABLE app.tours (
    tour_id integer NOT NULL,
    title character varying(150) NOT NULL,
    description text,
    country_id smallint NOT NULL,
    type_id smallint NOT NULL,
    partner_id integer NOT NULL,
    price numeric(10,2) NOT NULL,
    currency character(3) DEFAULT 'RUB'::bpchar NOT NULL,
    duration_days smallint NOT NULL,
    meal_plan character varying(20) DEFAULT 'AI'::character varying NOT NULL,
    hotel_category smallint,
    min_group_size smallint DEFAULT 1 NOT NULL,
    max_group_size smallint DEFAULT 20 NOT NULL,
    visa_required boolean DEFAULT false NOT NULL,
    segment_id integer DEFAULT 1 NOT NULL,
    CONSTRAINT chk_tours_duration CHECK ((duration_days > 0)),
    CONSTRAINT chk_tours_group_size CHECK ((max_group_size >= min_group_size)),
    CONSTRAINT chk_tours_hotel_cat CHECK (((hotel_category IS NULL) OR ((hotel_category >= 1) AND (hotel_category <= 5)))),
    CONSTRAINT chk_tours_meal_plan CHECK (((meal_plan)::text = ANY ((ARRAY['RO'::character varying, 'BB'::character varying, 'HB'::character varying, 'FB'::character varying, 'AI'::character varying, 'UAI'::character varying])::text[]))),
    CONSTRAINT chk_tours_price CHECK ((price > (0)::numeric))
);

ALTER TABLE ONLY app.tours FORCE ROW LEVEL SECURITY;


ALTER TABLE app.tours OWNER TO app_owner;

--
-- TOC entry 231 (class 1259 OID 107604)
-- Name: tours_tour_id_seq; Type: SEQUENCE; Schema: app; Owner: app_owner
--

ALTER TABLE app.tours ALTER COLUMN tour_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME app.tours_tour_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- TOC entry 257 (class 1259 OID 139354)
-- Name: v_active_clients; Type: VIEW; Schema: app; Owner: app_owner
--

CREATE VIEW app.v_active_clients AS
 SELECT clients.client_id,
    clients.last_name,
    clients.first_name,
    clients.middle_name,
    clients.birth_date,
    clients.email,
    clients.phone,
    clients.loyalty_status,
    clients.marketing_consent,
    clients.preferred_contact,
    clients.segment_id
   FROM app.clients
  WHERE (clients.marketing_consent = true)
  WITH CASCADED CHECK OPTION;


ALTER VIEW app.v_active_clients OWNER TO app_owner;

--
-- TOC entry 220 (class 1259 OID 107519)
-- Name: booking_statuses; Type: TABLE; Schema: ref; Owner: app_owner
--

CREATE TABLE ref.booking_statuses (
    status_id smallint NOT NULL,
    status_code character varying(20) NOT NULL,
    status_name character varying(50) NOT NULL
);


ALTER TABLE ref.booking_statuses OWNER TO app_owner;

--
-- TOC entry 255 (class 1259 OID 131162)
-- Name: segment; Type: TABLE; Schema: ref; Owner: postgres
--

CREATE TABLE ref.segment (
    segment_id integer NOT NULL,
    code character varying(32) NOT NULL,
    name character varying(100) NOT NULL
);


ALTER TABLE ref.segment OWNER TO postgres;

--
-- TOC entry 258 (class 1259 OID 139358)
-- Name: v_bookings_summary; Type: VIEW; Schema: app; Owner: app_owner
--

CREATE VIEW app.v_bookings_summary WITH (security_barrier='true') AS
 SELECT b.segment_id,
    s.code AS branch_code,
    s.name AS branch_name,
    st.status_code,
    st.status_name,
    count(b.booking_id) AS total_bookings,
    sum(b.num_travelers) AS total_travelers,
    sum((b.total_amount - COALESCE(b.discount_amount, (0)::numeric))) AS net_revenue,
    round(avg((b.total_amount - COALESCE(b.discount_amount, (0)::numeric))), 2) AS avg_booking_amount,
    min((b.total_amount - COALESCE(b.discount_amount, (0)::numeric))) AS min_booking_amount,
    max((b.total_amount - COALESCE(b.discount_amount, (0)::numeric))) AS max_booking_amount
   FROM ((app.bookings b
     JOIN ref.segment s ON ((b.segment_id = s.segment_id)))
     JOIN ref.booking_statuses st ON ((b.status_id = st.status_id)))
  GROUP BY b.segment_id, s.code, s.name, st.status_code, st.status_name;


ALTER VIEW app.v_bookings_summary OWNER TO app_owner;

--
-- TOC entry 247 (class 1259 OID 107767)
-- Name: data_change_log; Type: TABLE; Schema: audit; Owner: security_admin
--

CREATE TABLE audit.data_change_log (
    change_id bigint NOT NULL,
    changed_at timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    table_name text NOT NULL,
    operation text NOT NULL,
    row_pk text NOT NULL,
    changed_by name NOT NULL,
    CONSTRAINT data_change_log_operation_check CHECK ((operation = ANY (ARRAY['INSERT'::text, 'UPDATE'::text, 'DELETE'::text])))
);


ALTER TABLE audit.data_change_log OWNER TO security_admin;

--
-- TOC entry 4287 (class 0 OID 0)
-- Dependencies: 247
-- Name: TABLE data_change_log; Type: COMMENT; Schema: audit; Owner: security_admin
--

COMMENT ON TABLE audit.data_change_log IS 'журнал изменений строк в чувствительных таблицах (app.clients, app.payments)';


--
-- TOC entry 246 (class 1259 OID 107766)
-- Name: data_change_log_change_id_seq; Type: SEQUENCE; Schema: audit; Owner: security_admin
--

ALTER TABLE audit.data_change_log ALTER COLUMN change_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME audit.data_change_log_change_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- TOC entry 249 (class 1259 OID 114779)
-- Name: function_calls; Type: TABLE; Schema: audit; Owner: security_admin
--

CREATE TABLE audit.function_calls (
    call_id bigint NOT NULL,
    call_time timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    function_name character varying(100) NOT NULL,
    caller_role name NOT NULL,
    input_params jsonb,
    success boolean NOT NULL,
    error_message character varying(500)
);


ALTER TABLE audit.function_calls OWNER TO security_admin;

--
-- TOC entry 4289 (class 0 OID 0)
-- Dependencies: 249
-- Name: TABLE function_calls; Type: COMMENT; Schema: audit; Owner: security_admin
--

COMMENT ON TABLE audit.function_calls IS 'журнал вызовов SECURITY DEFINER-функций точечного повышения привилегий; заполняется только через audit.fn_log_function_call()';


--
-- TOC entry 4290 (class 0 OID 0)
-- Dependencies: 249
-- Name: COLUMN function_calls.caller_role; Type: COMMENT; Schema: audit; Owner: security_admin
--

COMMENT ON COLUMN audit.function_calls.caller_role IS 'session_user вызывающей сессии, а не current_user — чтобы не терять личность при SET ROLE';


--
-- TOC entry 4291 (class 0 OID 0)
-- Dependencies: 249
-- Name: COLUMN function_calls.error_message; Type: COMMENT; Schema: audit; Owner: security_admin
--

COMMENT ON COLUMN audit.function_calls.error_message IS 'текст исключения при неуспешном вызове (SQLERRM); дополнение к обязательному набору полей задания для полноты аудита';


--
-- TOC entry 248 (class 1259 OID 114778)
-- Name: function_calls_call_id_seq; Type: SEQUENCE; Schema: audit; Owner: security_admin
--

ALTER TABLE audit.function_calls ALTER COLUMN call_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME audit.function_calls_call_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- TOC entry 245 (class 1259 OID 107757)
-- Name: login_log; Type: TABLE; Schema: audit; Owner: security_admin
--

CREATE TABLE audit.login_log (
    log_id bigint NOT NULL,
    login_time timestamp with time zone DEFAULT clock_timestamp() NOT NULL,
    username name NOT NULL,
    client_ip inet,
    application character varying(100)
);


ALTER TABLE audit.login_log OWNER TO security_admin;

--
-- TOC entry 4293 (class 0 OID 0)
-- Dependencies: 245
-- Name: TABLE login_log; Type: COMMENT; Schema: audit; Owner: security_admin
--

COMMENT ON TABLE audit.login_log IS 'журнал входов пользователей в БД; заполняется только через audit.fn_log_login()';


--
-- TOC entry 244 (class 1259 OID 107756)
-- Name: login_log_log_id_seq; Type: SEQUENCE; Schema: audit; Owner: security_admin
--

ALTER TABLE audit.login_log ALTER COLUMN log_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME audit.login_log_log_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- TOC entry 260 (class 1259 OID 147547)
-- Name: row_change_log; Type: TABLE; Schema: audit; Owner: postgres
--

CREATE TABLE audit.row_change_log (
    change_id integer NOT NULL,
    changed_at timestamp with time zone DEFAULT now() NOT NULL,
    table_schema character varying(50) NOT NULL,
    table_name character varying(50) NOT NULL,
    operation character varying(10) NOT NULL,
    record_pk text NOT NULL,
    segment_id integer,
    changed_by text NOT NULL,
    old_data jsonb,
    new_data jsonb,
    CONSTRAINT row_change_log_operation_check CHECK (((operation)::text = ANY ((ARRAY['UPDATE'::character varying, 'DELETE'::character varying])::text[])))
);


ALTER TABLE audit.row_change_log OWNER TO postgres;

--
-- TOC entry 4295 (class 0 OID 0)
-- Dependencies: 260
-- Name: TABLE row_change_log; Type: COMMENT; Schema: audit; Owner: postgres
--

COMMENT ON TABLE audit.row_change_log IS 'Журнал истории изменений и удалений критичных записей схемы app с маскированием ПДн';


--
-- TOC entry 4296 (class 0 OID 0)
-- Dependencies: 260
-- Name: COLUMN row_change_log.old_data; Type: COMMENT; Schema: audit; Owner: postgres
--

COMMENT ON COLUMN audit.row_change_log.old_data IS 'Снимок состояния строки до выполнения UPDATE/DELETE в формате JSONB';


--
-- TOC entry 4297 (class 0 OID 0)
-- Dependencies: 260
-- Name: COLUMN row_change_log.new_data; Type: COMMENT; Schema: audit; Owner: postgres
--

COMMENT ON COLUMN audit.row_change_log.new_data IS 'Снимок состояния строки после выполнения UPDATE в формате JSONB (NULL при DELETE)';


--
-- TOC entry 261 (class 1259 OID 147567)
-- Name: row_change_log_archive; Type: TABLE; Schema: audit; Owner: postgres
--

CREATE TABLE audit.row_change_log_archive (
    change_id integer NOT NULL,
    changed_at timestamp with time zone NOT NULL,
    table_schema character varying(50) NOT NULL,
    table_name character varying(50) NOT NULL,
    operation character varying(10) NOT NULL,
    record_pk text NOT NULL,
    segment_id integer,
    changed_by text NOT NULL,
    old_data jsonb,
    new_data jsonb,
    archived_at timestamp with time zone DEFAULT now() NOT NULL
);


ALTER TABLE audit.row_change_log_archive OWNER TO postgres;

--
-- TOC entry 4299 (class 0 OID 0)
-- Dependencies: 261
-- Name: TABLE row_change_log_archive; Type: COMMENT; Schema: audit; Owner: postgres
--

COMMENT ON TABLE audit.row_change_log_archive IS 'Архивная таблица устаревших записей журнала изменений audit.row_change_log';


--
-- TOC entry 259 (class 1259 OID 147546)
-- Name: row_change_log_change_id_seq; Type: SEQUENCE; Schema: audit; Owner: postgres
--

CREATE SEQUENCE audit.row_change_log_change_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE audit.row_change_log_change_id_seq OWNER TO postgres;

--
-- TOC entry 4301 (class 0 OID 0)
-- Dependencies: 259
-- Name: row_change_log_change_id_seq; Type: SEQUENCE OWNED BY; Schema: audit; Owner: postgres
--

ALTER SEQUENCE audit.row_change_log_change_id_seq OWNED BY audit.row_change_log.change_id;


--
-- TOC entry 219 (class 1259 OID 107518)
-- Name: booking_statuses_status_id_seq; Type: SEQUENCE; Schema: ref; Owner: app_owner
--

ALTER TABLE ref.booking_statuses ALTER COLUMN status_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME ref.booking_statuses_status_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- TOC entry 216 (class 1259 OID 107501)
-- Name: countries; Type: TABLE; Schema: ref; Owner: app_owner
--

CREATE TABLE ref.countries (
    country_id smallint NOT NULL,
    iso_code character(2) NOT NULL,
    country_name character varying(100) NOT NULL
);


ALTER TABLE ref.countries OWNER TO app_owner;

--
-- TOC entry 4304 (class 0 OID 0)
-- Dependencies: 216
-- Name: TABLE countries; Type: COMMENT; Schema: ref; Owner: app_owner
--

COMMENT ON TABLE ref.countries IS 'справочник стран назначения туров';


--
-- TOC entry 4305 (class 0 OID 0)
-- Dependencies: 216
-- Name: COLUMN countries.iso_code; Type: COMMENT; Schema: ref; Owner: app_owner
--

COMMENT ON COLUMN ref.countries.iso_code IS 'код страны ISO 3166-1 alpha-2';


--
-- TOC entry 215 (class 1259 OID 107500)
-- Name: countries_country_id_seq; Type: SEQUENCE; Schema: ref; Owner: app_owner
--

ALTER TABLE ref.countries ALTER COLUMN country_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME ref.countries_country_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- TOC entry 222 (class 1259 OID 107527)
-- Name: payment_methods; Type: TABLE; Schema: ref; Owner: app_owner
--

CREATE TABLE ref.payment_methods (
    method_id smallint NOT NULL,
    method_code character varying(20) NOT NULL,
    method_name character varying(50) NOT NULL
);


ALTER TABLE ref.payment_methods OWNER TO app_owner;

--
-- TOC entry 221 (class 1259 OID 107526)
-- Name: payment_methods_method_id_seq; Type: SEQUENCE; Schema: ref; Owner: app_owner
--

ALTER TABLE ref.payment_methods ALTER COLUMN method_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME ref.payment_methods_method_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- TOC entry 256 (class 1259 OID 131169)
-- Name: role_segment; Type: TABLE; Schema: ref; Owner: postgres
--

CREATE TABLE ref.role_segment (
    role_name name NOT NULL,
    segment_id integer NOT NULL
);


ALTER TABLE ref.role_segment OWNER TO postgres;

--
-- TOC entry 218 (class 1259 OID 107511)
-- Name: tour_types; Type: TABLE; Schema: ref; Owner: app_owner
--

CREATE TABLE ref.tour_types (
    type_id smallint NOT NULL,
    type_name character varying(50) NOT NULL
);


ALTER TABLE ref.tour_types OWNER TO app_owner;

--
-- TOC entry 4311 (class 0 OID 0)
-- Dependencies: 218
-- Name: TABLE tour_types; Type: COMMENT; Schema: ref; Owner: app_owner
--

COMMENT ON TABLE ref.tour_types IS 'справочник типов туров (пляжный, экскурсионный и т.п.)';


--
-- TOC entry 217 (class 1259 OID 107510)
-- Name: tour_types_type_id_seq; Type: SEQUENCE; Schema: ref; Owner: app_owner
--

ALTER TABLE ref.tour_types ALTER COLUMN type_id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME ref.tour_types_type_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- TOC entry 243 (class 1259 OID 107749)
-- Name: import_bookings; Type: TABLE; Schema: stg; Owner: app_owner
--

CREATE TABLE stg.import_bookings (
    row_no integer NOT NULL,
    client_email character varying(120),
    tour_title character varying(150),
    booking_date date,
    total_amount numeric(10,2),
    loaded_at timestamp with time zone DEFAULT now() NOT NULL,
    processed boolean DEFAULT false NOT NULL
);


ALTER TABLE stg.import_bookings OWNER TO app_owner;

--
-- TOC entry 242 (class 1259 OID 107748)
-- Name: import_bookings_row_no_seq; Type: SEQUENCE; Schema: stg; Owner: app_owner
--

ALTER TABLE stg.import_bookings ALTER COLUMN row_no ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME stg.import_bookings_row_no_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- TOC entry 241 (class 1259 OID 107741)
-- Name: import_clients; Type: TABLE; Schema: stg; Owner: app_owner
--

CREATE TABLE stg.import_clients (
    row_no integer NOT NULL,
    full_name character varying(150),
    birth_date date,
    email character varying(120),
    phone character varying(20),
    passport_plain character varying(20),
    passport_country_code character(2),
    loaded_at timestamp with time zone DEFAULT now() NOT NULL,
    processed boolean DEFAULT false NOT NULL
);


ALTER TABLE stg.import_clients OWNER TO app_owner;

--
-- TOC entry 240 (class 1259 OID 107740)
-- Name: import_clients_row_no_seq; Type: SEQUENCE; Schema: stg; Owner: app_owner
--

ALTER TABLE stg.import_clients ALTER COLUMN row_no ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME stg.import_clients_row_no_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);


--
-- TOC entry 3793 (class 2604 OID 107549)
-- Name: clients client_id; Type: DEFAULT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.clients ALTER COLUMN client_id SET DEFAULT nextval('app.clients_client_id_seq'::regclass);


--
-- TOC entry 3792 (class 2604 OID 107538)
-- Name: employees employee_id; Type: DEFAULT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.employees ALTER COLUMN employee_id SET DEFAULT nextval('app.employees_employee_id_seq'::regclass);


--
-- TOC entry 3831 (class 2604 OID 147550)
-- Name: row_change_log change_id; Type: DEFAULT; Schema: audit; Owner: postgres
--

ALTER TABLE ONLY audit.row_change_log ALTER COLUMN change_id SET DEFAULT nextval('audit.row_change_log_change_id_seq'::regclass);


--
-- TOC entry 3934 (class 2606 OID 122991)
-- Name: bench_check bench_check_pkey; Type: CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.bench_check
    ADD CONSTRAINT bench_check_pkey PRIMARY KEY (id);


--
-- TOC entry 3936 (class 2606 OID 122997)
-- Name: bench_trigger bench_trigger_pkey; Type: CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.bench_trigger
    ADD CONSTRAINT bench_trigger_pkey PRIMARY KEY (id);


--
-- TOC entry 3916 (class 2606 OID 107694)
-- Name: booking_travelers booking_travelers_pkey; Type: CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.booking_travelers
    ADD CONSTRAINT booking_travelers_pkey PRIMARY KEY (booking_id, client_id);


--
-- TOC entry 3908 (class 2606 OID 107669)
-- Name: bookings bookings_pkey; Type: CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.bookings
    ADD CONSTRAINT bookings_pkey PRIMARY KEY (booking_id);


--
-- TOC entry 3879 (class 2606 OID 107559)
-- Name: clients clients_email_key; Type: CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.clients
    ADD CONSTRAINT clients_email_key UNIQUE (email);


--
-- TOC entry 3881 (class 2606 OID 107557)
-- Name: clients clients_pkey; Type: CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.clients
    ADD CONSTRAINT clients_pkey PRIMARY KEY (client_id);


--
-- TOC entry 3891 (class 2606 OID 107596)
-- Name: contracts contracts_pkey; Type: CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.contracts
    ADD CONSTRAINT contracts_pkey PRIMARY KEY (contract_id);


--
-- TOC entry 3875 (class 2606 OID 107544)
-- Name: employees employees_email_key; Type: CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.employees
    ADD CONSTRAINT employees_email_key UNIQUE (email);


--
-- TOC entry 3877 (class 2606 OID 107542)
-- Name: employees employees_pkey; Type: CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.employees
    ADD CONSTRAINT employees_pkey PRIMARY KEY (employee_id);


--
-- TOC entry 3887 (class 2606 OID 107578)
-- Name: partners partners_inn_key; Type: CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.partners
    ADD CONSTRAINT partners_inn_key UNIQUE (inn);


--
-- TOC entry 3889 (class 2606 OID 107576)
-- Name: partners partners_pkey; Type: CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.partners
    ADD CONSTRAINT partners_pkey PRIMARY KEY (partner_id);


--
-- TOC entry 3922 (class 2606 OID 107718)
-- Name: payments payments_pkey; Type: CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.payments
    ADD CONSTRAINT payments_pkey PRIMARY KEY (payment_id);


--
-- TOC entry 3904 (class 2606 OID 107647)
-- Name: routes routes_pkey; Type: CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.routes
    ADD CONSTRAINT routes_pkey PRIMARY KEY (route_id);


--
-- TOC entry 3900 (class 2606 OID 107621)
-- Name: tours tours_pkey; Type: CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.tours
    ADD CONSTRAINT tours_pkey PRIMARY KEY (tour_id);


--
-- TOC entry 3895 (class 2606 OID 107598)
-- Name: contracts uq_contracts_partner_no; Type: CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.contracts
    ADD CONSTRAINT uq_contracts_partner_no UNIQUE (partner_id, contract_no);


--
-- TOC entry 3906 (class 2606 OID 107649)
-- Name: routes uq_routes_tour_seq; Type: CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.routes
    ADD CONSTRAINT uq_routes_tour_seq UNIQUE (tour_id, sequence_no);


--
-- TOC entry 3930 (class 2606 OID 107775)
-- Name: data_change_log data_change_log_pkey; Type: CONSTRAINT; Schema: audit; Owner: security_admin
--

ALTER TABLE ONLY audit.data_change_log
    ADD CONSTRAINT data_change_log_pkey PRIMARY KEY (change_id);


--
-- TOC entry 3932 (class 2606 OID 114786)
-- Name: function_calls function_calls_pkey; Type: CONSTRAINT; Schema: audit; Owner: security_admin
--

ALTER TABLE ONLY audit.function_calls
    ADD CONSTRAINT function_calls_pkey PRIMARY KEY (call_id);


--
-- TOC entry 3928 (class 2606 OID 107764)
-- Name: login_log login_log_pkey; Type: CONSTRAINT; Schema: audit; Owner: security_admin
--

ALTER TABLE ONLY audit.login_log
    ADD CONSTRAINT login_log_pkey PRIMARY KEY (log_id);


--
-- TOC entry 3949 (class 2606 OID 147574)
-- Name: row_change_log_archive row_change_log_archive_pkey; Type: CONSTRAINT; Schema: audit; Owner: postgres
--

ALTER TABLE ONLY audit.row_change_log_archive
    ADD CONSTRAINT row_change_log_archive_pkey PRIMARY KEY (change_id);


--
-- TOC entry 3946 (class 2606 OID 147556)
-- Name: row_change_log row_change_log_pkey; Type: CONSTRAINT; Schema: audit; Owner: postgres
--

ALTER TABLE ONLY audit.row_change_log
    ADD CONSTRAINT row_change_log_pkey PRIMARY KEY (change_id);


--
-- TOC entry 3867 (class 2606 OID 107523)
-- Name: booking_statuses booking_statuses_pkey; Type: CONSTRAINT; Schema: ref; Owner: app_owner
--

ALTER TABLE ONLY ref.booking_statuses
    ADD CONSTRAINT booking_statuses_pkey PRIMARY KEY (status_id);


--
-- TOC entry 3869 (class 2606 OID 107525)
-- Name: booking_statuses booking_statuses_status_code_key; Type: CONSTRAINT; Schema: ref; Owner: app_owner
--

ALTER TABLE ONLY ref.booking_statuses
    ADD CONSTRAINT booking_statuses_status_code_key UNIQUE (status_code);


--
-- TOC entry 3857 (class 2606 OID 107509)
-- Name: countries countries_country_name_key; Type: CONSTRAINT; Schema: ref; Owner: app_owner
--

ALTER TABLE ONLY ref.countries
    ADD CONSTRAINT countries_country_name_key UNIQUE (country_name);


--
-- TOC entry 3859 (class 2606 OID 107507)
-- Name: countries countries_iso_code_key; Type: CONSTRAINT; Schema: ref; Owner: app_owner
--

ALTER TABLE ONLY ref.countries
    ADD CONSTRAINT countries_iso_code_key UNIQUE (iso_code);


--
-- TOC entry 3861 (class 2606 OID 107505)
-- Name: countries countries_pkey; Type: CONSTRAINT; Schema: ref; Owner: app_owner
--

ALTER TABLE ONLY ref.countries
    ADD CONSTRAINT countries_pkey PRIMARY KEY (country_id);


--
-- TOC entry 3871 (class 2606 OID 107533)
-- Name: payment_methods payment_methods_method_code_key; Type: CONSTRAINT; Schema: ref; Owner: app_owner
--

ALTER TABLE ONLY ref.payment_methods
    ADD CONSTRAINT payment_methods_method_code_key UNIQUE (method_code);


--
-- TOC entry 3873 (class 2606 OID 107531)
-- Name: payment_methods payment_methods_pkey; Type: CONSTRAINT; Schema: ref; Owner: app_owner
--

ALTER TABLE ONLY ref.payment_methods
    ADD CONSTRAINT payment_methods_pkey PRIMARY KEY (method_id);


--
-- TOC entry 3943 (class 2606 OID 131173)
-- Name: role_segment role_segment_pkey; Type: CONSTRAINT; Schema: ref; Owner: postgres
--

ALTER TABLE ONLY ref.role_segment
    ADD CONSTRAINT role_segment_pkey PRIMARY KEY (role_name, segment_id);


--
-- TOC entry 3938 (class 2606 OID 131168)
-- Name: segment segment_code_key; Type: CONSTRAINT; Schema: ref; Owner: postgres
--

ALTER TABLE ONLY ref.segment
    ADD CONSTRAINT segment_code_key UNIQUE (code);


--
-- TOC entry 3940 (class 2606 OID 131166)
-- Name: segment segment_pkey; Type: CONSTRAINT; Schema: ref; Owner: postgres
--

ALTER TABLE ONLY ref.segment
    ADD CONSTRAINT segment_pkey PRIMARY KEY (segment_id);


--
-- TOC entry 3863 (class 2606 OID 107515)
-- Name: tour_types tour_types_pkey; Type: CONSTRAINT; Schema: ref; Owner: app_owner
--

ALTER TABLE ONLY ref.tour_types
    ADD CONSTRAINT tour_types_pkey PRIMARY KEY (type_id);


--
-- TOC entry 3865 (class 2606 OID 107517)
-- Name: tour_types tour_types_type_name_key; Type: CONSTRAINT; Schema: ref; Owner: app_owner
--

ALTER TABLE ONLY ref.tour_types
    ADD CONSTRAINT tour_types_type_name_key UNIQUE (type_name);


--
-- TOC entry 3926 (class 2606 OID 107755)
-- Name: import_bookings import_bookings_pkey; Type: CONSTRAINT; Schema: stg; Owner: app_owner
--

ALTER TABLE ONLY stg.import_bookings
    ADD CONSTRAINT import_bookings_pkey PRIMARY KEY (row_no);


--
-- TOC entry 3924 (class 2606 OID 107747)
-- Name: import_clients import_clients_pkey; Type: CONSTRAINT; Schema: stg; Owner: app_owner
--

ALTER TABLE ONLY stg.import_clients
    ADD CONSTRAINT import_clients_pkey PRIMARY KEY (row_no);


--
-- TOC entry 3917 (class 1259 OID 131233)
-- Name: idx_booking_travelers_segment; Type: INDEX; Schema: app; Owner: app_owner
--

CREATE INDEX idx_booking_travelers_segment ON app.booking_travelers USING btree (segment_id, booking_id, client_id);


--
-- TOC entry 3909 (class 1259 OID 107729)
-- Name: idx_bookings_client_id; Type: INDEX; Schema: app; Owner: app_owner
--

CREATE INDEX idx_bookings_client_id ON app.bookings USING btree (client_id);


--
-- TOC entry 3910 (class 1259 OID 107731)
-- Name: idx_bookings_employee_id; Type: INDEX; Schema: app; Owner: app_owner
--

CREATE INDEX idx_bookings_employee_id ON app.bookings USING btree (employee_id);


--
-- TOC entry 3911 (class 1259 OID 131232)
-- Name: idx_bookings_segment; Type: INDEX; Schema: app; Owner: app_owner
--

CREATE INDEX idx_bookings_segment ON app.bookings USING btree (segment_id, booking_id);


--
-- TOC entry 3912 (class 1259 OID 147623)
-- Name: idx_bookings_segment_status; Type: INDEX; Schema: app; Owner: app_owner
--

CREATE INDEX idx_bookings_segment_status ON app.bookings USING btree (segment_id, status_id) INCLUDE (booking_id, total_amount);


--
-- TOC entry 3913 (class 1259 OID 107732)
-- Name: idx_bookings_status_id; Type: INDEX; Schema: app; Owner: app_owner
--

CREATE INDEX idx_bookings_status_id ON app.bookings USING btree (status_id);


--
-- TOC entry 3914 (class 1259 OID 107730)
-- Name: idx_bookings_tour_id; Type: INDEX; Schema: app; Owner: app_owner
--

CREATE INDEX idx_bookings_tour_id ON app.bookings USING btree (tour_id);


--
-- TOC entry 3882 (class 1259 OID 107738)
-- Name: idx_clients_email; Type: INDEX; Schema: app; Owner: app_owner
--

CREATE INDEX idx_clients_email ON app.clients USING btree (email);


--
-- TOC entry 3883 (class 1259 OID 131231)
-- Name: idx_clients_segment; Type: INDEX; Schema: app; Owner: app_owner
--

CREATE INDEX idx_clients_segment ON app.clients USING btree (segment_id, client_id);


--
-- TOC entry 3892 (class 1259 OID 107737)
-- Name: idx_contracts_partner_id; Type: INDEX; Schema: app; Owner: app_owner
--

CREATE INDEX idx_contracts_partner_id ON app.contracts USING btree (partner_id);


--
-- TOC entry 3893 (class 1259 OID 131228)
-- Name: idx_contracts_segment; Type: INDEX; Schema: app; Owner: app_owner
--

CREATE INDEX idx_contracts_segment ON app.contracts USING btree (segment_id, contract_id);


--
-- TOC entry 3884 (class 1259 OID 107739)
-- Name: idx_partners_country_id; Type: INDEX; Schema: app; Owner: app_owner
--

CREATE INDEX idx_partners_country_id ON app.partners USING btree (country_id);


--
-- TOC entry 3885 (class 1259 OID 131227)
-- Name: idx_partners_segment; Type: INDEX; Schema: app; Owner: app_owner
--

CREATE INDEX idx_partners_segment ON app.partners USING btree (segment_id, partner_id);


--
-- TOC entry 3918 (class 1259 OID 107736)
-- Name: idx_payments_booking_id; Type: INDEX; Schema: app; Owner: app_owner
--

CREATE INDEX idx_payments_booking_id ON app.payments USING btree (booking_id);


--
-- TOC entry 3919 (class 1259 OID 131234)
-- Name: idx_payments_segment; Type: INDEX; Schema: app; Owner: app_owner
--

CREATE INDEX idx_payments_segment ON app.payments USING btree (segment_id, payment_id);


--
-- TOC entry 3920 (class 1259 OID 147624)
-- Name: idx_payments_segment_status_paid; Type: INDEX; Schema: app; Owner: app_owner
--

CREATE INDEX idx_payments_segment_status_paid ON app.payments USING btree (segment_id, status, paid_at);


--
-- TOC entry 3901 (class 1259 OID 131229)
-- Name: idx_routes_segment; Type: INDEX; Schema: app; Owner: app_owner
--

CREATE INDEX idx_routes_segment ON app.routes USING btree (segment_id, route_id);


--
-- TOC entry 3902 (class 1259 OID 107733)
-- Name: idx_routes_tour_id; Type: INDEX; Schema: app; Owner: app_owner
--

CREATE INDEX idx_routes_tour_id ON app.routes USING btree (tour_id);


--
-- TOC entry 3896 (class 1259 OID 107734)
-- Name: idx_tours_country_id; Type: INDEX; Schema: app; Owner: app_owner
--

CREATE INDEX idx_tours_country_id ON app.tours USING btree (country_id);


--
-- TOC entry 3897 (class 1259 OID 107735)
-- Name: idx_tours_partner_id; Type: INDEX; Schema: app; Owner: app_owner
--

CREATE INDEX idx_tours_partner_id ON app.tours USING btree (partner_id);


--
-- TOC entry 3898 (class 1259 OID 131230)
-- Name: idx_tours_segment; Type: INDEX; Schema: app; Owner: app_owner
--

CREATE INDEX idx_tours_segment ON app.tours USING btree (segment_id, tour_id);


--
-- TOC entry 3947 (class 1259 OID 147575)
-- Name: idx_row_change_log_archive_changed_at; Type: INDEX; Schema: audit; Owner: postgres
--

CREATE INDEX idx_row_change_log_archive_changed_at ON audit.row_change_log_archive USING btree (changed_at);


--
-- TOC entry 3944 (class 1259 OID 147557)
-- Name: idx_row_change_log_changed_at; Type: INDEX; Schema: audit; Owner: postgres
--

CREATE INDEX idx_row_change_log_changed_at ON audit.row_change_log USING btree (changed_at);


--
-- TOC entry 3941 (class 1259 OID 131235)
-- Name: idx_role_segment_lookup; Type: INDEX; Schema: ref; Owner: postgres
--

CREATE INDEX idx_role_segment_lookup ON ref.role_segment USING btree (role_name, segment_id);


--
-- TOC entry 3974 (class 2620 OID 147620)
-- Name: clients trg_audit_clients_changes; Type: TRIGGER; Schema: app; Owner: app_owner
--

CREATE TRIGGER trg_audit_clients_changes AFTER DELETE OR UPDATE ON app.clients FOR EACH ROW EXECUTE FUNCTION audit.trg_audit_clients();


--
-- TOC entry 3977 (class 2620 OID 147621)
-- Name: payments trg_audit_payments_changes; Type: TRIGGER; Schema: app; Owner: app_owner
--

CREATE TRIGGER trg_audit_payments_changes AFTER DELETE OR UPDATE ON app.payments FOR EACH ROW EXECUTE FUNCTION audit.trg_audit_payments();


--
-- TOC entry 3976 (class 2620 OID 147622)
-- Name: tours trg_audit_tours_changes; Type: TRIGGER; Schema: app; Owner: app_owner
--

CREATE TRIGGER trg_audit_tours_changes AFTER DELETE OR UPDATE ON app.tours FOR EACH ROW EXECUTE FUNCTION audit.trg_audit_tours();


--
-- TOC entry 3979 (class 2620 OID 147596)
-- Name: bench_trigger trg_bench_dates; Type: TRIGGER; Schema: app; Owner: app_owner
--

CREATE TRIGGER trg_bench_dates BEFORE INSERT OR UPDATE ON app.bench_trigger FOR EACH ROW EXECUTE FUNCTION app.fn_trg_check_dates();


--
-- TOC entry 3975 (class 2620 OID 107777)
-- Name: clients trg_clients_audit; Type: TRIGGER; Schema: app; Owner: app_owner
--

CREATE TRIGGER trg_clients_audit AFTER INSERT OR DELETE OR UPDATE ON app.clients FOR EACH ROW EXECUTE FUNCTION audit.fn_trg_log_data_change('client_id');


--
-- TOC entry 3978 (class 2620 OID 107778)
-- Name: payments trg_payments_audit; Type: TRIGGER; Schema: app; Owner: app_owner
--

CREATE TRIGGER trg_payments_audit AFTER INSERT OR DELETE OR UPDATE ON app.payments FOR EACH ROW EXECUTE FUNCTION audit.fn_trg_log_data_change('payment_id');


--
-- TOC entry 3967 (class 2606 OID 107695)
-- Name: booking_travelers booking_travelers_booking_id_fkey; Type: FK CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.booking_travelers
    ADD CONSTRAINT booking_travelers_booking_id_fkey FOREIGN KEY (booking_id) REFERENCES app.bookings(booking_id) ON DELETE CASCADE;


--
-- TOC entry 3968 (class 2606 OID 107700)
-- Name: booking_travelers booking_travelers_client_id_fkey; Type: FK CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.booking_travelers
    ADD CONSTRAINT booking_travelers_client_id_fkey FOREIGN KEY (client_id) REFERENCES app.clients(client_id);


--
-- TOC entry 3969 (class 2606 OID 131216)
-- Name: booking_travelers booking_travelers_segment_id_fkey; Type: FK CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.booking_travelers
    ADD CONSTRAINT booking_travelers_segment_id_fkey FOREIGN KEY (segment_id) REFERENCES ref.segment(segment_id);


--
-- TOC entry 3962 (class 2606 OID 107670)
-- Name: bookings bookings_client_id_fkey; Type: FK CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.bookings
    ADD CONSTRAINT bookings_client_id_fkey FOREIGN KEY (client_id) REFERENCES app.clients(client_id);


--
-- TOC entry 3963 (class 2606 OID 107680)
-- Name: bookings bookings_employee_id_fkey; Type: FK CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.bookings
    ADD CONSTRAINT bookings_employee_id_fkey FOREIGN KEY (employee_id) REFERENCES app.employees(employee_id);


--
-- TOC entry 3964 (class 2606 OID 131210)
-- Name: bookings bookings_segment_id_fkey; Type: FK CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.bookings
    ADD CONSTRAINT bookings_segment_id_fkey FOREIGN KEY (segment_id) REFERENCES ref.segment(segment_id);


--
-- TOC entry 3965 (class 2606 OID 107685)
-- Name: bookings bookings_status_id_fkey; Type: FK CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.bookings
    ADD CONSTRAINT bookings_status_id_fkey FOREIGN KEY (status_id) REFERENCES ref.booking_statuses(status_id);


--
-- TOC entry 3966 (class 2606 OID 107675)
-- Name: bookings bookings_tour_id_fkey; Type: FK CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.bookings
    ADD CONSTRAINT bookings_tour_id_fkey FOREIGN KEY (tour_id) REFERENCES app.tours(tour_id);


--
-- TOC entry 3950 (class 2606 OID 107560)
-- Name: clients clients_passport_country_fkey; Type: FK CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.clients
    ADD CONSTRAINT clients_passport_country_fkey FOREIGN KEY (passport_country) REFERENCES ref.countries(country_id);


--
-- TOC entry 3951 (class 2606 OID 131204)
-- Name: clients clients_segment_id_fkey; Type: FK CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.clients
    ADD CONSTRAINT clients_segment_id_fkey FOREIGN KEY (segment_id) REFERENCES ref.segment(segment_id);


--
-- TOC entry 3954 (class 2606 OID 107599)
-- Name: contracts contracts_partner_id_fkey; Type: FK CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.contracts
    ADD CONSTRAINT contracts_partner_id_fkey FOREIGN KEY (partner_id) REFERENCES app.partners(partner_id);


--
-- TOC entry 3955 (class 2606 OID 131186)
-- Name: contracts contracts_segment_id_fkey; Type: FK CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.contracts
    ADD CONSTRAINT contracts_segment_id_fkey FOREIGN KEY (segment_id) REFERENCES ref.segment(segment_id);


--
-- TOC entry 3952 (class 2606 OID 107579)
-- Name: partners partners_country_id_fkey; Type: FK CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.partners
    ADD CONSTRAINT partners_country_id_fkey FOREIGN KEY (country_id) REFERENCES ref.countries(country_id);


--
-- TOC entry 3953 (class 2606 OID 131180)
-- Name: partners partners_segment_id_fkey; Type: FK CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.partners
    ADD CONSTRAINT partners_segment_id_fkey FOREIGN KEY (segment_id) REFERENCES ref.segment(segment_id);


--
-- TOC entry 3970 (class 2606 OID 107719)
-- Name: payments payments_booking_id_fkey; Type: FK CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.payments
    ADD CONSTRAINT payments_booking_id_fkey FOREIGN KEY (booking_id) REFERENCES app.bookings(booking_id);


--
-- TOC entry 3971 (class 2606 OID 107724)
-- Name: payments payments_method_id_fkey; Type: FK CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.payments
    ADD CONSTRAINT payments_method_id_fkey FOREIGN KEY (method_id) REFERENCES ref.payment_methods(method_id);


--
-- TOC entry 3972 (class 2606 OID 131222)
-- Name: payments payments_segment_id_fkey; Type: FK CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.payments
    ADD CONSTRAINT payments_segment_id_fkey FOREIGN KEY (segment_id) REFERENCES ref.segment(segment_id);


--
-- TOC entry 3960 (class 2606 OID 131192)
-- Name: routes routes_segment_id_fkey; Type: FK CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.routes
    ADD CONSTRAINT routes_segment_id_fkey FOREIGN KEY (segment_id) REFERENCES ref.segment(segment_id);


--
-- TOC entry 3961 (class 2606 OID 107650)
-- Name: routes routes_tour_id_fkey; Type: FK CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.routes
    ADD CONSTRAINT routes_tour_id_fkey FOREIGN KEY (tour_id) REFERENCES app.tours(tour_id) ON DELETE CASCADE;


--
-- TOC entry 3956 (class 2606 OID 107622)
-- Name: tours tours_country_id_fkey; Type: FK CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.tours
    ADD CONSTRAINT tours_country_id_fkey FOREIGN KEY (country_id) REFERENCES ref.countries(country_id);


--
-- TOC entry 3957 (class 2606 OID 107632)
-- Name: tours tours_partner_id_fkey; Type: FK CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.tours
    ADD CONSTRAINT tours_partner_id_fkey FOREIGN KEY (partner_id) REFERENCES app.partners(partner_id);


--
-- TOC entry 3958 (class 2606 OID 131198)
-- Name: tours tours_segment_id_fkey; Type: FK CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.tours
    ADD CONSTRAINT tours_segment_id_fkey FOREIGN KEY (segment_id) REFERENCES ref.segment(segment_id);


--
-- TOC entry 3959 (class 2606 OID 107627)
-- Name: tours tours_type_id_fkey; Type: FK CONSTRAINT; Schema: app; Owner: app_owner
--

ALTER TABLE ONLY app.tours
    ADD CONSTRAINT tours_type_id_fkey FOREIGN KEY (type_id) REFERENCES ref.tour_types(type_id);


--
-- TOC entry 3973 (class 2606 OID 131174)
-- Name: role_segment role_segment_segment_id_fkey; Type: FK CONSTRAINT; Schema: ref; Owner: postgres
--

ALTER TABLE ONLY ref.role_segment
    ADD CONSTRAINT role_segment_segment_id_fkey FOREIGN KEY (segment_id) REFERENCES ref.segment(segment_id);


--
-- TOC entry 4127 (class 0 OID 107690)
-- Dependencies: 237
-- Name: booking_travelers; Type: ROW SECURITY; Schema: app; Owner: app_owner
--

ALTER TABLE app.booking_travelers ENABLE ROW LEVEL SECURITY;

--
-- TOC entry 4156 (class 3256 OID 131264)
-- Name: booking_travelers booking_travelers_delete; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY booking_travelers_delete ON app.booking_travelers FOR DELETE TO app_writer, app_owner, dml_admin USING (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4154 (class 3256 OID 131262)
-- Name: booking_travelers booking_travelers_insert; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY booking_travelers_insert ON app.booking_travelers FOR INSERT TO app_writer, app_owner, dml_admin WITH CHECK (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4153 (class 3256 OID 131261)
-- Name: booking_travelers booking_travelers_select; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY booking_travelers_select ON app.booking_travelers FOR SELECT TO app_reader, app_writer, app_owner, auditor, dml_admin USING (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4155 (class 3256 OID 131263)
-- Name: booking_travelers booking_travelers_update; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY booking_travelers_update ON app.booking_travelers FOR UPDATE TO app_writer, app_owner, dml_admin USING (app.rls_segment_allowed(segment_id)) WITH CHECK (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4126 (class 0 OID 107656)
-- Dependencies: 236
-- Name: bookings; Type: ROW SECURITY; Schema: app; Owner: app_owner
--

ALTER TABLE app.bookings ENABLE ROW LEVEL SECURITY;

--
-- TOC entry 4152 (class 3256 OID 131260)
-- Name: bookings bookings_delete; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY bookings_delete ON app.bookings FOR DELETE TO app_writer, app_owner, dml_admin USING (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4168 (class 3256 OID 147610)
-- Name: bookings bookings_delete_seg; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY bookings_delete_seg ON app.bookings FOR DELETE TO app_writer, app_owner, dml_admin USING (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4150 (class 3256 OID 131258)
-- Name: bookings bookings_insert; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY bookings_insert ON app.bookings FOR INSERT TO app_writer, app_owner, dml_admin WITH CHECK (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4166 (class 3256 OID 147608)
-- Name: bookings bookings_insert_seg; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY bookings_insert_seg ON app.bookings FOR INSERT TO app_writer, app_owner, dml_admin WITH CHECK (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4149 (class 3256 OID 131257)
-- Name: bookings bookings_select; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY bookings_select ON app.bookings FOR SELECT TO app_reader, app_writer, app_owner, auditor, dml_admin USING (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4165 (class 3256 OID 147607)
-- Name: bookings bookings_select_seg; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY bookings_select_seg ON app.bookings FOR SELECT TO app_reader, app_writer, app_owner, auditor, dml_admin USING (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4151 (class 3256 OID 131259)
-- Name: bookings bookings_update; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY bookings_update ON app.bookings FOR UPDATE TO app_writer, app_owner, dml_admin USING (app.rls_segment_allowed(segment_id)) WITH CHECK (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4167 (class 3256 OID 147609)
-- Name: bookings bookings_update_seg; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY bookings_update_seg ON app.bookings FOR UPDATE TO app_writer, app_owner, dml_admin USING (app.rls_segment_allowed(segment_id)) WITH CHECK (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4121 (class 0 OID 107546)
-- Dependencies: 226
-- Name: clients; Type: ROW SECURITY; Schema: app; Owner: app_owner
--

ALTER TABLE app.clients ENABLE ROW LEVEL SECURITY;

--
-- TOC entry 4148 (class 3256 OID 131256)
-- Name: clients clients_delete; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY clients_delete ON app.clients FOR DELETE TO app_writer, app_owner, dml_admin USING (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4164 (class 3256 OID 147606)
-- Name: clients clients_delete_seg; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY clients_delete_seg ON app.clients FOR DELETE TO app_writer, app_owner, dml_admin USING (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4146 (class 3256 OID 131254)
-- Name: clients clients_insert; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY clients_insert ON app.clients FOR INSERT TO app_writer, app_owner, dml_admin WITH CHECK (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4162 (class 3256 OID 147604)
-- Name: clients clients_insert_seg; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY clients_insert_seg ON app.clients FOR INSERT TO app_writer, app_owner, dml_admin WITH CHECK (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4145 (class 3256 OID 131253)
-- Name: clients clients_select; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY clients_select ON app.clients FOR SELECT TO app_reader, app_writer, app_owner, auditor, dml_admin USING (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4161 (class 3256 OID 147603)
-- Name: clients clients_select_seg; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY clients_select_seg ON app.clients FOR SELECT TO app_reader, app_writer, app_owner, auditor, dml_admin USING (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4147 (class 3256 OID 131255)
-- Name: clients clients_update; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY clients_update ON app.clients FOR UPDATE TO app_writer, app_owner, dml_admin USING (app.rls_segment_allowed(segment_id)) WITH CHECK (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4163 (class 3256 OID 147605)
-- Name: clients clients_update_seg; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY clients_update_seg ON app.clients FOR UPDATE TO app_writer, app_owner, dml_admin USING (app.rls_segment_allowed(segment_id)) WITH CHECK (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4123 (class 0 OID 107585)
-- Dependencies: 230
-- Name: contracts; Type: ROW SECURITY; Schema: app; Owner: app_owner
--

ALTER TABLE app.contracts ENABLE ROW LEVEL SECURITY;

--
-- TOC entry 4136 (class 3256 OID 131244)
-- Name: contracts contracts_delete; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY contracts_delete ON app.contracts FOR DELETE TO app_writer, app_owner, dml_admin USING (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4134 (class 3256 OID 131242)
-- Name: contracts contracts_insert; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY contracts_insert ON app.contracts FOR INSERT TO app_writer, app_owner, dml_admin WITH CHECK (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4133 (class 3256 OID 131241)
-- Name: contracts contracts_select; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY contracts_select ON app.contracts FOR SELECT TO app_reader, app_writer, app_owner, auditor, dml_admin USING (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4135 (class 3256 OID 131243)
-- Name: contracts contracts_update; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY contracts_update ON app.contracts FOR UPDATE TO app_writer, app_owner, dml_admin USING (app.rls_segment_allowed(segment_id)) WITH CHECK (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4122 (class 0 OID 107566)
-- Dependencies: 228
-- Name: partners; Type: ROW SECURITY; Schema: app; Owner: app_owner
--

ALTER TABLE app.partners ENABLE ROW LEVEL SECURITY;

--
-- TOC entry 4132 (class 3256 OID 131240)
-- Name: partners partners_delete; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY partners_delete ON app.partners FOR DELETE TO app_writer, app_owner, dml_admin USING (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4130 (class 3256 OID 131238)
-- Name: partners partners_insert; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY partners_insert ON app.partners FOR INSERT TO app_writer, app_owner, dml_admin WITH CHECK (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4129 (class 3256 OID 131237)
-- Name: partners partners_select; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY partners_select ON app.partners FOR SELECT TO app_reader, app_writer, app_owner, auditor, dml_admin USING (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4131 (class 3256 OID 131239)
-- Name: partners partners_update; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY partners_update ON app.partners FOR UPDATE TO app_writer, app_owner, dml_admin USING (app.rls_segment_allowed(segment_id)) WITH CHECK (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4128 (class 0 OID 107706)
-- Dependencies: 239
-- Name: payments; Type: ROW SECURITY; Schema: app; Owner: app_owner
--

ALTER TABLE app.payments ENABLE ROW LEVEL SECURITY;

--
-- TOC entry 4160 (class 3256 OID 131268)
-- Name: payments payments_delete; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY payments_delete ON app.payments FOR DELETE TO app_writer, app_owner, dml_admin USING (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4172 (class 3256 OID 147614)
-- Name: payments payments_delete_seg; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY payments_delete_seg ON app.payments FOR DELETE TO app_writer, app_owner, dml_admin USING (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4158 (class 3256 OID 131266)
-- Name: payments payments_insert; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY payments_insert ON app.payments FOR INSERT TO app_writer, app_owner, dml_admin WITH CHECK (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4170 (class 3256 OID 147612)
-- Name: payments payments_insert_seg; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY payments_insert_seg ON app.payments FOR INSERT TO app_writer, app_owner, dml_admin WITH CHECK (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4157 (class 3256 OID 131265)
-- Name: payments payments_select; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY payments_select ON app.payments FOR SELECT TO app_reader, app_writer, app_owner, auditor, dml_admin USING (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4169 (class 3256 OID 147611)
-- Name: payments payments_select_seg; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY payments_select_seg ON app.payments FOR SELECT TO app_reader, app_writer, app_owner, auditor, dml_admin USING (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4159 (class 3256 OID 131267)
-- Name: payments payments_update; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY payments_update ON app.payments FOR UPDATE TO app_writer, app_owner, dml_admin USING (app.rls_segment_allowed(segment_id)) WITH CHECK (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4171 (class 3256 OID 147613)
-- Name: payments payments_update_seg; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY payments_update_seg ON app.payments FOR UPDATE TO app_writer, app_owner, dml_admin USING (app.rls_segment_allowed(segment_id)) WITH CHECK (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4125 (class 0 OID 107638)
-- Dependencies: 234
-- Name: routes; Type: ROW SECURITY; Schema: app; Owner: app_owner
--

ALTER TABLE app.routes ENABLE ROW LEVEL SECURITY;

--
-- TOC entry 4140 (class 3256 OID 131248)
-- Name: routes routes_delete; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY routes_delete ON app.routes FOR DELETE TO app_writer, app_owner, dml_admin USING (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4138 (class 3256 OID 131246)
-- Name: routes routes_insert; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY routes_insert ON app.routes FOR INSERT TO app_writer, app_owner, dml_admin WITH CHECK (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4137 (class 3256 OID 131245)
-- Name: routes routes_select; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY routes_select ON app.routes FOR SELECT TO app_reader, app_writer, app_owner, auditor, dml_admin USING (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4139 (class 3256 OID 131247)
-- Name: routes routes_update; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY routes_update ON app.routes FOR UPDATE TO app_writer, app_owner, dml_admin USING (app.rls_segment_allowed(segment_id)) WITH CHECK (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4124 (class 0 OID 107605)
-- Dependencies: 232
-- Name: tours; Type: ROW SECURITY; Schema: app; Owner: app_owner
--

ALTER TABLE app.tours ENABLE ROW LEVEL SECURITY;

--
-- TOC entry 4144 (class 3256 OID 131252)
-- Name: tours tours_delete; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY tours_delete ON app.tours FOR DELETE TO app_writer, app_owner, dml_admin USING (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4176 (class 3256 OID 147618)
-- Name: tours tours_delete_seg; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY tours_delete_seg ON app.tours FOR DELETE TO app_writer, app_owner, dml_admin USING (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4142 (class 3256 OID 131250)
-- Name: tours tours_insert; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY tours_insert ON app.tours FOR INSERT TO app_writer, app_owner, dml_admin WITH CHECK (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4174 (class 3256 OID 147616)
-- Name: tours tours_insert_seg; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY tours_insert_seg ON app.tours FOR INSERT TO app_writer, app_owner, dml_admin WITH CHECK (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4141 (class 3256 OID 131249)
-- Name: tours tours_select; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY tours_select ON app.tours FOR SELECT TO app_reader, app_writer, app_owner, auditor, dml_admin USING (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4173 (class 3256 OID 147615)
-- Name: tours tours_select_seg; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY tours_select_seg ON app.tours FOR SELECT TO app_reader, app_writer, app_owner, auditor, dml_admin USING (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4143 (class 3256 OID 131251)
-- Name: tours tours_update; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY tours_update ON app.tours FOR UPDATE TO app_writer, app_owner, dml_admin USING (app.rls_segment_allowed(segment_id)) WITH CHECK (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4175 (class 3256 OID 147617)
-- Name: tours tours_update_seg; Type: POLICY; Schema: app; Owner: app_owner
--

CREATE POLICY tours_update_seg ON app.tours FOR UPDATE TO app_writer, app_owner, dml_admin USING (app.rls_segment_allowed(segment_id)) WITH CHECK (app.rls_segment_allowed(segment_id));


--
-- TOC entry 4183 (class 0 OID 0)
-- Dependencies: 8
-- Name: SCHEMA app; Type: ACL; Schema: -; Owner: app_owner
--

GRANT USAGE ON SCHEMA app TO app_reader;
GRANT USAGE ON SCHEMA app TO app_writer;
GRANT USAGE ON SCHEMA app TO dml_admin;
GRANT ALL ON SCHEMA app TO ddl_admin;
GRANT ALL ON SCHEMA app TO security_admin;
GRANT USAGE ON SCHEMA app TO auditor;


--
-- TOC entry 4185 (class 0 OID 0)
-- Dependencies: 7
-- Name: SCHEMA audit; Type: ACL; Schema: -; Owner: security_admin
--

GRANT USAGE ON SCHEMA audit TO auditor;
GRANT USAGE ON SCHEMA audit TO app_reader;
GRANT USAGE ON SCHEMA audit TO app_writer;
GRANT USAGE ON SCHEMA audit TO app_owner;
GRANT USAGE ON SCHEMA audit TO ddl_admin;
GRANT USAGE ON SCHEMA audit TO dml_admin;
GRANT USAGE ON SCHEMA audit TO u_write;
GRANT USAGE ON SCHEMA audit TO u_read;
GRANT USAGE ON SCHEMA audit TO u_audit1;
GRANT USAGE ON SCHEMA audit TO u_dba;
GRANT USAGE ON SCHEMA audit TO u_dml;
GRANT USAGE ON SCHEMA audit TO u_sec;
GRANT USAGE ON SCHEMA audit TO svc_audit_logger;


--
-- TOC entry 4186 (class 0 OID 0)
-- Dependencies: 10
-- Name: SCHEMA public; Type: ACL; Schema: -; Owner: user
--

REVOKE USAGE ON SCHEMA public FROM PUBLIC;


--
-- TOC entry 4188 (class 0 OID 0)
-- Dependencies: 9
-- Name: SCHEMA ref; Type: ACL; Schema: -; Owner: app_owner
--

GRANT USAGE ON SCHEMA ref TO app_reader;
GRANT USAGE ON SCHEMA ref TO app_writer;
GRANT USAGE ON SCHEMA ref TO dml_admin;
GRANT ALL ON SCHEMA ref TO ddl_admin;
GRANT ALL ON SCHEMA ref TO security_admin;
GRANT USAGE ON SCHEMA ref TO auditor;


--
-- TOC entry 4190 (class 0 OID 0)
-- Dependencies: 11
-- Name: SCHEMA stg; Type: ACL; Schema: -; Owner: app_owner
--

GRANT USAGE ON SCHEMA stg TO dml_admin;
GRANT ALL ON SCHEMA stg TO ddl_admin;
GRANT ALL ON SCHEMA stg TO security_admin;


--
-- TOC entry 4193 (class 0 OID 0)
-- Dependencies: 363
-- Name: FUNCTION fn_cancel_booking(p_booking_id integer, p_reason text); Type: ACL; Schema: app; Owner: app_owner
--

REVOKE ALL ON FUNCTION app.fn_cancel_booking(p_booking_id integer, p_reason text) FROM PUBLIC;
GRANT ALL ON FUNCTION app.fn_cancel_booking(p_booking_id integer, p_reason text) TO app_writer;


--
-- TOC entry 4195 (class 0 OID 0)
-- Dependencies: 322
-- Name: FUNCTION fn_cancel_booking(p_booking_id integer, p_reason character varying); Type: ACL; Schema: app; Owner: app_owner
--

REVOKE ALL ON FUNCTION app.fn_cancel_booking(p_booking_id integer, p_reason character varying) FROM PUBLIC;
GRANT ALL ON FUNCTION app.fn_cancel_booking(p_booking_id integer, p_reason character varying) TO app_writer;


--
-- TOC entry 4196 (class 0 OID 0)
-- Dependencies: 332
-- Name: FUNCTION fn_decrypt_pii(p_cipher bytea, p_key text); Type: ACL; Schema: app; Owner: security_admin
--

REVOKE ALL ON FUNCTION app.fn_decrypt_pii(p_cipher bytea, p_key text) FROM PUBLIC;
GRANT ALL ON FUNCTION app.fn_decrypt_pii(p_cipher bytea, p_key text) TO app_owner;


--
-- TOC entry 4197 (class 0 OID 0)
-- Dependencies: 331
-- Name: FUNCTION fn_encrypt_pii(p_plain text, p_key text); Type: ACL; Schema: app; Owner: security_admin
--

REVOKE ALL ON FUNCTION app.fn_encrypt_pii(p_plain text, p_key text) FROM PUBLIC;
GRANT ALL ON FUNCTION app.fn_encrypt_pii(p_plain text, p_key text) TO app_owner;
GRANT ALL ON FUNCTION app.fn_encrypt_pii(p_plain text, p_key text) TO dml_admin;


--
-- TOC entry 4199 (class 0 OID 0)
-- Dependencies: 334
-- Name: FUNCTION fn_register_partner(p_partner_name character varying, p_partner_type character varying, p_inn character varying, p_contact_email character varying, p_country_iso character); Type: ACL; Schema: app; Owner: app_owner
--

REVOKE ALL ON FUNCTION app.fn_register_partner(p_partner_name character varying, p_partner_type character varying, p_inn character varying, p_contact_email character varying, p_country_iso character) FROM PUBLIC;
GRANT ALL ON FUNCTION app.fn_register_partner(p_partner_name character varying, p_partner_type character varying, p_inn character varying, p_contact_email character varying, p_country_iso character) TO app_writer;


--
-- TOC entry 4200 (class 0 OID 0)
-- Dependencies: 365
-- Name: FUNCTION fn_register_partner(p_name character varying, p_type character varying, p_inn character varying, p_email character varying, p_country_id smallint, p_segment_id integer); Type: ACL; Schema: app; Owner: app_owner
--

REVOKE ALL ON FUNCTION app.fn_register_partner(p_name character varying, p_type character varying, p_inn character varying, p_email character varying, p_country_id smallint, p_segment_id integer) FROM PUBLIC;
GRANT ALL ON FUNCTION app.fn_register_partner(p_name character varying, p_type character varying, p_inn character varying, p_email character varying, p_country_id smallint, p_segment_id integer) TO app_writer;


--
-- TOC entry 4201 (class 0 OID 0)
-- Dependencies: 366
-- Name: FUNCTION fn_register_payment(p_booking_id integer, p_method_id smallint, p_amount numeric, p_card_last4 character); Type: ACL; Schema: app; Owner: app_owner
--

REVOKE ALL ON FUNCTION app.fn_register_payment(p_booking_id integer, p_method_id smallint, p_amount numeric, p_card_last4 character) FROM PUBLIC;
GRANT ALL ON FUNCTION app.fn_register_payment(p_booking_id integer, p_method_id smallint, p_amount numeric, p_card_last4 character) TO app_writer;


--
-- TOC entry 4203 (class 0 OID 0)
-- Dependencies: 335
-- Name: FUNCTION fn_register_payment(p_booking_id integer, p_method_code character varying, p_amount numeric, p_card_last4 character); Type: ACL; Schema: app; Owner: app_owner
--

REVOKE ALL ON FUNCTION app.fn_register_payment(p_booking_id integer, p_method_code character varying, p_amount numeric, p_card_last4 character) FROM PUBLIC;
GRANT ALL ON FUNCTION app.fn_register_payment(p_booking_id integer, p_method_code character varying, p_amount numeric, p_card_last4 character) TO app_writer;


--
-- TOC entry 4204 (class 0 OID 0)
-- Dependencies: 321
-- Name: FUNCTION fn_trg_check_dates(); Type: ACL; Schema: app; Owner: app_owner
--

REVOKE ALL ON FUNCTION app.fn_trg_check_dates() FROM PUBLIC;


--
-- TOC entry 4205 (class 0 OID 0)
-- Dependencies: 327
-- Name: FUNCTION rls_segment_allowed(p_segment_id integer); Type: ACL; Schema: app; Owner: postgres
--

REVOKE ALL ON FUNCTION app.rls_segment_allowed(p_segment_id integer) FROM PUBLIC;
GRANT ALL ON FUNCTION app.rls_segment_allowed(p_segment_id integer) TO app_owner;
GRANT ALL ON FUNCTION app.rls_segment_allowed(p_segment_id integer) TO app_reader;
GRANT ALL ON FUNCTION app.rls_segment_allowed(p_segment_id integer) TO app_writer;
GRANT ALL ON FUNCTION app.rls_segment_allowed(p_segment_id integer) TO auditor;
GRANT ALL ON FUNCTION app.rls_segment_allowed(p_segment_id integer) TO dml_admin;


--
-- TOC entry 4206 (class 0 OID 0)
-- Dependencies: 364
-- Name: FUNCTION set_session_ctx(p_segment_id integer, p_actor_id text); Type: ACL; Schema: app; Owner: postgres
--

REVOKE ALL ON FUNCTION app.set_session_ctx(p_segment_id integer, p_actor_id text) FROM PUBLIC;
GRANT ALL ON FUNCTION app.set_session_ctx(p_segment_id integer, p_actor_id text) TO app_reader;
GRANT ALL ON FUNCTION app.set_session_ctx(p_segment_id integer, p_actor_id text) TO app_writer;
GRANT ALL ON FUNCTION app.set_session_ctx(p_segment_id integer, p_actor_id text) TO auditor;
GRANT ALL ON FUNCTION app.set_session_ctx(p_segment_id integer, p_actor_id text) TO app_owner;
GRANT ALL ON FUNCTION app.set_session_ctx(p_segment_id integer, p_actor_id text) TO dml_admin;


--
-- TOC entry 4208 (class 0 OID 0)
-- Dependencies: 368
-- Name: FUNCTION backup_audit_logs(days_interval integer); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.backup_audit_logs(days_interval integer) FROM PUBLIC;
GRANT ALL ON FUNCTION audit.backup_audit_logs(days_interval integer) TO auditor;


--
-- TOC entry 4209 (class 0 OID 0)
-- Dependencies: 337
-- Name: FUNCTION dblink(text); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink(text) FROM PUBLIC;


--
-- TOC entry 4210 (class 0 OID 0)
-- Dependencies: 338
-- Name: FUNCTION dblink(text, boolean); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink(text, boolean) FROM PUBLIC;


--
-- TOC entry 4211 (class 0 OID 0)
-- Dependencies: 359
-- Name: FUNCTION dblink(text, text); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink(text, text) FROM PUBLIC;


--
-- TOC entry 4212 (class 0 OID 0)
-- Dependencies: 336
-- Name: FUNCTION dblink(text, text, boolean); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink(text, text, boolean) FROM PUBLIC;


--
-- TOC entry 4213 (class 0 OID 0)
-- Dependencies: 345
-- Name: FUNCTION dblink_build_sql_delete(text, int2vector, integer, text[]); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink_build_sql_delete(text, int2vector, integer, text[]) FROM PUBLIC;


--
-- TOC entry 4214 (class 0 OID 0)
-- Dependencies: 344
-- Name: FUNCTION dblink_build_sql_insert(text, int2vector, integer, text[], text[]); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink_build_sql_insert(text, int2vector, integer, text[], text[]) FROM PUBLIC;


--
-- TOC entry 4215 (class 0 OID 0)
-- Dependencies: 346
-- Name: FUNCTION dblink_build_sql_update(text, int2vector, integer, text[], text[]); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink_build_sql_update(text, int2vector, integer, text[], text[]) FROM PUBLIC;


--
-- TOC entry 4216 (class 0 OID 0)
-- Dependencies: 311
-- Name: FUNCTION dblink_cancel_query(text); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink_cancel_query(text) FROM PUBLIC;


--
-- TOC entry 4217 (class 0 OID 0)
-- Dependencies: 355
-- Name: FUNCTION dblink_close(text); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink_close(text) FROM PUBLIC;


--
-- TOC entry 4218 (class 0 OID 0)
-- Dependencies: 356
-- Name: FUNCTION dblink_close(text, boolean); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink_close(text, boolean) FROM PUBLIC;


--
-- TOC entry 4219 (class 0 OID 0)
-- Dependencies: 357
-- Name: FUNCTION dblink_close(text, text); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink_close(text, text) FROM PUBLIC;


--
-- TOC entry 4220 (class 0 OID 0)
-- Dependencies: 358
-- Name: FUNCTION dblink_close(text, text, boolean); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink_close(text, text, boolean) FROM PUBLIC;


--
-- TOC entry 4221 (class 0 OID 0)
-- Dependencies: 309
-- Name: FUNCTION dblink_connect(text); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink_connect(text) FROM PUBLIC;


--
-- TOC entry 4222 (class 0 OID 0)
-- Dependencies: 310
-- Name: FUNCTION dblink_connect(text, text); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink_connect(text, text) FROM PUBLIC;


--
-- TOC entry 4223 (class 0 OID 0)
-- Dependencies: 347
-- Name: FUNCTION dblink_current_query(); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink_current_query() FROM PUBLIC;


--
-- TOC entry 4224 (class 0 OID 0)
-- Dependencies: 323
-- Name: FUNCTION dblink_disconnect(); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink_disconnect() FROM PUBLIC;


--
-- TOC entry 4225 (class 0 OID 0)
-- Dependencies: 324
-- Name: FUNCTION dblink_disconnect(text); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink_disconnect(text) FROM PUBLIC;


--
-- TOC entry 4226 (class 0 OID 0)
-- Dependencies: 312
-- Name: FUNCTION dblink_error_message(text); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink_error_message(text) FROM PUBLIC;


--
-- TOC entry 4227 (class 0 OID 0)
-- Dependencies: 341
-- Name: FUNCTION dblink_exec(text); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink_exec(text) FROM PUBLIC;


--
-- TOC entry 4228 (class 0 OID 0)
-- Dependencies: 342
-- Name: FUNCTION dblink_exec(text, boolean); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink_exec(text, boolean) FROM PUBLIC;


--
-- TOC entry 4229 (class 0 OID 0)
-- Dependencies: 339
-- Name: FUNCTION dblink_exec(text, text); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink_exec(text, text) FROM PUBLIC;


--
-- TOC entry 4230 (class 0 OID 0)
-- Dependencies: 340
-- Name: FUNCTION dblink_exec(text, text, boolean); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink_exec(text, text, boolean) FROM PUBLIC;


--
-- TOC entry 4231 (class 0 OID 0)
-- Dependencies: 319
-- Name: FUNCTION dblink_fdw_validator(options text[], catalog oid); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink_fdw_validator(options text[], catalog oid) FROM PUBLIC;


--
-- TOC entry 4232 (class 0 OID 0)
-- Dependencies: 330
-- Name: FUNCTION dblink_fetch(text, integer); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink_fetch(text, integer) FROM PUBLIC;


--
-- TOC entry 4233 (class 0 OID 0)
-- Dependencies: 352
-- Name: FUNCTION dblink_fetch(text, integer, boolean); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink_fetch(text, integer, boolean) FROM PUBLIC;


--
-- TOC entry 4234 (class 0 OID 0)
-- Dependencies: 353
-- Name: FUNCTION dblink_fetch(text, text, integer); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink_fetch(text, text, integer) FROM PUBLIC;


--
-- TOC entry 4235 (class 0 OID 0)
-- Dependencies: 354
-- Name: FUNCTION dblink_fetch(text, text, integer, boolean); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink_fetch(text, text, integer, boolean) FROM PUBLIC;


--
-- TOC entry 4236 (class 0 OID 0)
-- Dependencies: 314
-- Name: FUNCTION dblink_get_connections(); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink_get_connections() FROM PUBLIC;


--
-- TOC entry 4237 (class 0 OID 0)
-- Dependencies: 317
-- Name: FUNCTION dblink_get_notify(OUT notify_name text, OUT be_pid integer, OUT extra text); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink_get_notify(OUT notify_name text, OUT be_pid integer, OUT extra text) FROM PUBLIC;


--
-- TOC entry 4238 (class 0 OID 0)
-- Dependencies: 318
-- Name: FUNCTION dblink_get_notify(conname text, OUT notify_name text, OUT be_pid integer, OUT extra text); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink_get_notify(conname text, OUT notify_name text, OUT be_pid integer, OUT extra text) FROM PUBLIC;


--
-- TOC entry 4239 (class 0 OID 0)
-- Dependencies: 343
-- Name: FUNCTION dblink_get_pkey(text); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink_get_pkey(text) FROM PUBLIC;


--
-- TOC entry 4240 (class 0 OID 0)
-- Dependencies: 351
-- Name: FUNCTION dblink_get_result(text); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink_get_result(text) FROM PUBLIC;


--
-- TOC entry 4241 (class 0 OID 0)
-- Dependencies: 313
-- Name: FUNCTION dblink_get_result(text, boolean); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink_get_result(text, boolean) FROM PUBLIC;


--
-- TOC entry 4242 (class 0 OID 0)
-- Dependencies: 349
-- Name: FUNCTION dblink_is_busy(text); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink_is_busy(text) FROM PUBLIC;


--
-- TOC entry 4243 (class 0 OID 0)
-- Dependencies: 325
-- Name: FUNCTION dblink_open(text, text); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink_open(text, text) FROM PUBLIC;


--
-- TOC entry 4244 (class 0 OID 0)
-- Dependencies: 326
-- Name: FUNCTION dblink_open(text, text, boolean); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink_open(text, text, boolean) FROM PUBLIC;


--
-- TOC entry 4245 (class 0 OID 0)
-- Dependencies: 328
-- Name: FUNCTION dblink_open(text, text, text); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink_open(text, text, text) FROM PUBLIC;


--
-- TOC entry 4246 (class 0 OID 0)
-- Dependencies: 329
-- Name: FUNCTION dblink_open(text, text, text, boolean); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink_open(text, text, text, boolean) FROM PUBLIC;


--
-- TOC entry 4247 (class 0 OID 0)
-- Dependencies: 348
-- Name: FUNCTION dblink_send_query(text, text); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.dblink_send_query(text, text) FROM PUBLIC;


--
-- TOC entry 4248 (class 0 OID 0)
-- Dependencies: 320
-- Name: FUNCTION fn_log_function_call(p_function_name character varying, p_caller_role name, p_input_params jsonb, p_success boolean, p_error_message character varying); Type: ACL; Schema: audit; Owner: security_admin
--

REVOKE ALL ON FUNCTION audit.fn_log_function_call(p_function_name character varying, p_caller_role name, p_input_params jsonb, p_success boolean, p_error_message character varying) FROM PUBLIC;
GRANT ALL ON FUNCTION audit.fn_log_function_call(p_function_name character varying, p_caller_role name, p_input_params jsonb, p_success boolean, p_error_message character varying) TO app_owner;


--
-- TOC entry 4249 (class 0 OID 0)
-- Dependencies: 361
-- Name: FUNCTION fn_log_login(); Type: ACL; Schema: audit; Owner: security_admin
--

REVOKE ALL ON FUNCTION audit.fn_log_login() FROM PUBLIC;
GRANT ALL ON FUNCTION audit.fn_log_login() TO app_reader;
GRANT ALL ON FUNCTION audit.fn_log_login() TO app_writer;
GRANT ALL ON FUNCTION audit.fn_log_login() TO app_owner;
GRANT ALL ON FUNCTION audit.fn_log_login() TO auditor;
GRANT ALL ON FUNCTION audit.fn_log_login() TO ddl_admin;
GRANT ALL ON FUNCTION audit.fn_log_login() TO dml_admin;
GRANT ALL ON FUNCTION audit.fn_log_login() TO u_ivan;
GRANT ALL ON FUNCTION audit.fn_log_login() TO u_alina;
GRANT ALL ON FUNCTION audit.fn_log_login() TO u_audit1;
GRANT ALL ON FUNCTION audit.fn_log_login() TO u_dba;
GRANT ALL ON FUNCTION audit.fn_log_login() TO u_dml;
GRANT ALL ON FUNCTION audit.fn_log_login() TO u_sec;


--
-- TOC entry 4250 (class 0 OID 0)
-- Dependencies: 350
-- Name: FUNCTION fn_trg_log_data_change(); Type: ACL; Schema: audit; Owner: security_admin
--

REVOKE ALL ON FUNCTION audit.fn_trg_log_data_change() FROM PUBLIC;


--
-- TOC entry 4251 (class 0 OID 0)
-- Dependencies: 360
-- Name: FUNCTION get_actor(); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.get_actor() FROM PUBLIC;


--
-- TOC entry 4252 (class 0 OID 0)
-- Dependencies: 362
-- Name: FUNCTION trg_audit_clients(); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.trg_audit_clients() FROM PUBLIC;


--
-- TOC entry 4253 (class 0 OID 0)
-- Dependencies: 367
-- Name: FUNCTION trg_audit_payments(); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.trg_audit_payments() FROM PUBLIC;


--
-- TOC entry 4254 (class 0 OID 0)
-- Dependencies: 333
-- Name: FUNCTION trg_audit_tours(); Type: ACL; Schema: audit; Owner: postgres
--

REVOKE ALL ON FUNCTION audit.trg_audit_tours() FROM PUBLIC;


--
-- TOC entry 4255 (class 0 OID 0)
-- Dependencies: 252
-- Name: TABLE bench_check; Type: ACL; Schema: app; Owner: app_owner
--

GRANT SELECT ON TABLE app.bench_check TO app_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE app.bench_check TO app_writer;
GRANT SELECT,INSERT,REFERENCES,DELETE,TRIGGER,TRUNCATE,UPDATE ON TABLE app.bench_check TO dml_admin;
GRANT SELECT ON TABLE app.bench_check TO auditor;


--
-- TOC entry 4256 (class 0 OID 0)
-- Dependencies: 251
-- Name: SEQUENCE bench_check_id_seq; Type: ACL; Schema: app; Owner: app_owner
--

GRANT SELECT,USAGE ON SEQUENCE app.bench_check_id_seq TO app_writer;
GRANT ALL ON SEQUENCE app.bench_check_id_seq TO dml_admin;


--
-- TOC entry 4257 (class 0 OID 0)
-- Dependencies: 254
-- Name: TABLE bench_trigger; Type: ACL; Schema: app; Owner: app_owner
--

GRANT SELECT ON TABLE app.bench_trigger TO app_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE app.bench_trigger TO app_writer;
GRANT SELECT,INSERT,REFERENCES,DELETE,TRIGGER,TRUNCATE,UPDATE ON TABLE app.bench_trigger TO dml_admin;
GRANT SELECT ON TABLE app.bench_trigger TO auditor;


--
-- TOC entry 4258 (class 0 OID 0)
-- Dependencies: 253
-- Name: SEQUENCE bench_trigger_id_seq; Type: ACL; Schema: app; Owner: app_owner
--

GRANT SELECT,USAGE ON SEQUENCE app.bench_trigger_id_seq TO app_writer;
GRANT ALL ON SEQUENCE app.bench_trigger_id_seq TO dml_admin;


--
-- TOC entry 4259 (class 0 OID 0)
-- Dependencies: 237
-- Name: TABLE booking_travelers; Type: ACL; Schema: app; Owner: app_owner
--

GRANT SELECT ON TABLE app.booking_travelers TO app_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE app.booking_travelers TO app_writer;
GRANT SELECT,INSERT,REFERENCES,DELETE,TRIGGER,TRUNCATE,UPDATE ON TABLE app.booking_travelers TO dml_admin;
GRANT SELECT ON TABLE app.booking_travelers TO auditor;


--
-- TOC entry 4260 (class 0 OID 0)
-- Dependencies: 236
-- Name: TABLE bookings; Type: ACL; Schema: app; Owner: app_owner
--

GRANT SELECT ON TABLE app.bookings TO app_reader;
GRANT SELECT,INSERT,DELETE ON TABLE app.bookings TO app_writer;
GRANT SELECT,INSERT,REFERENCES,DELETE,TRIGGER,TRUNCATE,UPDATE ON TABLE app.bookings TO dml_admin;
GRANT SELECT ON TABLE app.bookings TO auditor;


--
-- TOC entry 4261 (class 0 OID 0)
-- Dependencies: 236 4260
-- Name: COLUMN bookings.confirmed_at; Type: ACL; Schema: app; Owner: app_owner
--

GRANT UPDATE(confirmed_at) ON TABLE app.bookings TO app_writer;


--
-- TOC entry 4262 (class 0 OID 0)
-- Dependencies: 236 4260
-- Name: COLUMN bookings.num_travelers; Type: ACL; Schema: app; Owner: app_owner
--

GRANT UPDATE(num_travelers) ON TABLE app.bookings TO app_writer;


--
-- TOC entry 4263 (class 0 OID 0)
-- Dependencies: 236 4260
-- Name: COLUMN bookings.special_requests; Type: ACL; Schema: app; Owner: app_owner
--

GRANT UPDATE(special_requests) ON TABLE app.bookings TO app_writer;


--
-- TOC entry 4264 (class 0 OID 0)
-- Dependencies: 235
-- Name: SEQUENCE bookings_booking_id_seq; Type: ACL; Schema: app; Owner: app_owner
--

GRANT SELECT,USAGE ON SEQUENCE app.bookings_booking_id_seq TO app_writer;
GRANT ALL ON SEQUENCE app.bookings_booking_id_seq TO dml_admin;


--
-- TOC entry 4265 (class 0 OID 0)
-- Dependencies: 226
-- Name: TABLE clients; Type: ACL; Schema: app; Owner: app_owner
--

GRANT SELECT ON TABLE app.clients TO app_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE app.clients TO app_writer;
GRANT SELECT,INSERT,REFERENCES,DELETE,TRIGGER,TRUNCATE,UPDATE ON TABLE app.clients TO dml_admin;
GRANT SELECT ON TABLE app.clients TO auditor;


--
-- TOC entry 4267 (class 0 OID 0)
-- Dependencies: 225
-- Name: SEQUENCE clients_client_id_seq; Type: ACL; Schema: app; Owner: app_owner
--

GRANT SELECT,USAGE ON SEQUENCE app.clients_client_id_seq TO app_writer;
GRANT ALL ON SEQUENCE app.clients_client_id_seq TO dml_admin;


--
-- TOC entry 4269 (class 0 OID 0)
-- Dependencies: 230
-- Name: TABLE contracts; Type: ACL; Schema: app; Owner: app_owner
--

GRANT SELECT ON TABLE app.contracts TO app_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE app.contracts TO app_writer;
GRANT SELECT,INSERT,REFERENCES,DELETE,TRIGGER,TRUNCATE,UPDATE ON TABLE app.contracts TO dml_admin;
GRANT SELECT ON TABLE app.contracts TO auditor;


--
-- TOC entry 4270 (class 0 OID 0)
-- Dependencies: 229
-- Name: SEQUENCE contracts_contract_id_seq; Type: ACL; Schema: app; Owner: app_owner
--

GRANT SELECT,USAGE ON SEQUENCE app.contracts_contract_id_seq TO app_writer;
GRANT ALL ON SEQUENCE app.contracts_contract_id_seq TO dml_admin;


--
-- TOC entry 4271 (class 0 OID 0)
-- Dependencies: 224
-- Name: TABLE employees; Type: ACL; Schema: app; Owner: app_owner
--

GRANT SELECT ON TABLE app.employees TO app_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE app.employees TO app_writer;
GRANT SELECT,INSERT,REFERENCES,DELETE,TRIGGER,TRUNCATE,UPDATE ON TABLE app.employees TO dml_admin;
GRANT SELECT ON TABLE app.employees TO auditor;


--
-- TOC entry 4273 (class 0 OID 0)
-- Dependencies: 223
-- Name: SEQUENCE employees_employee_id_seq; Type: ACL; Schema: app; Owner: app_owner
--

GRANT SELECT,USAGE ON SEQUENCE app.employees_employee_id_seq TO app_writer;
GRANT ALL ON SEQUENCE app.employees_employee_id_seq TO dml_admin;


--
-- TOC entry 4275 (class 0 OID 0)
-- Dependencies: 228
-- Name: TABLE partners; Type: ACL; Schema: app; Owner: app_owner
--

GRANT SELECT ON TABLE app.partners TO app_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE app.partners TO app_writer;
GRANT SELECT,INSERT,REFERENCES,DELETE,TRIGGER,TRUNCATE,UPDATE ON TABLE app.partners TO dml_admin;
GRANT SELECT ON TABLE app.partners TO auditor;


--
-- TOC entry 4276 (class 0 OID 0)
-- Dependencies: 227
-- Name: SEQUENCE partners_partner_id_seq; Type: ACL; Schema: app; Owner: app_owner
--

GRANT SELECT,USAGE ON SEQUENCE app.partners_partner_id_seq TO app_writer;
GRANT ALL ON SEQUENCE app.partners_partner_id_seq TO dml_admin;


--
-- TOC entry 4277 (class 0 OID 0)
-- Dependencies: 239
-- Name: TABLE payments; Type: ACL; Schema: app; Owner: app_owner
--

GRANT SELECT ON TABLE app.payments TO app_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE app.payments TO app_writer;
GRANT SELECT,INSERT,REFERENCES,DELETE,TRIGGER,TRUNCATE,UPDATE ON TABLE app.payments TO dml_admin;
GRANT SELECT ON TABLE app.payments TO auditor;


--
-- TOC entry 4278 (class 0 OID 0)
-- Dependencies: 238
-- Name: SEQUENCE payments_payment_id_seq; Type: ACL; Schema: app; Owner: app_owner
--

GRANT SELECT,USAGE ON SEQUENCE app.payments_payment_id_seq TO app_writer;
GRANT ALL ON SEQUENCE app.payments_payment_id_seq TO dml_admin;


--
-- TOC entry 4279 (class 0 OID 0)
-- Dependencies: 234
-- Name: TABLE routes; Type: ACL; Schema: app; Owner: app_owner
--

GRANT SELECT ON TABLE app.routes TO app_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE app.routes TO app_writer;
GRANT SELECT,INSERT,REFERENCES,DELETE,TRIGGER,TRUNCATE,UPDATE ON TABLE app.routes TO dml_admin;
GRANT SELECT ON TABLE app.routes TO auditor;


--
-- TOC entry 4280 (class 0 OID 0)
-- Dependencies: 233
-- Name: SEQUENCE routes_route_id_seq; Type: ACL; Schema: app; Owner: app_owner
--

GRANT SELECT,USAGE ON SEQUENCE app.routes_route_id_seq TO app_writer;
GRANT ALL ON SEQUENCE app.routes_route_id_seq TO dml_admin;


--
-- TOC entry 4281 (class 0 OID 0)
-- Dependencies: 232
-- Name: TABLE tours; Type: ACL; Schema: app; Owner: app_owner
--

GRANT SELECT ON TABLE app.tours TO app_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE app.tours TO app_writer;
GRANT SELECT,INSERT,REFERENCES,DELETE,TRIGGER,TRUNCATE,UPDATE ON TABLE app.tours TO dml_admin;
GRANT SELECT ON TABLE app.tours TO auditor;


--
-- TOC entry 4282 (class 0 OID 0)
-- Dependencies: 231
-- Name: SEQUENCE tours_tour_id_seq; Type: ACL; Schema: app; Owner: app_owner
--

GRANT SELECT,USAGE ON SEQUENCE app.tours_tour_id_seq TO app_writer;
GRANT ALL ON SEQUENCE app.tours_tour_id_seq TO dml_admin;


--
-- TOC entry 4283 (class 0 OID 0)
-- Dependencies: 257
-- Name: TABLE v_active_clients; Type: ACL; Schema: app; Owner: app_owner
--

GRANT SELECT ON TABLE app.v_active_clients TO app_reader;
GRANT SELECT,INSERT,UPDATE ON TABLE app.v_active_clients TO app_writer;
GRANT SELECT,INSERT,REFERENCES,DELETE,TRIGGER,TRUNCATE,UPDATE ON TABLE app.v_active_clients TO dml_admin;
GRANT SELECT ON TABLE app.v_active_clients TO auditor;


--
-- TOC entry 4284 (class 0 OID 0)
-- Dependencies: 220
-- Name: TABLE booking_statuses; Type: ACL; Schema: ref; Owner: app_owner
--

GRANT SELECT ON TABLE ref.booking_statuses TO app_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE ref.booking_statuses TO app_writer;
GRANT SELECT,INSERT,REFERENCES,DELETE,TRIGGER,TRUNCATE,UPDATE ON TABLE ref.booking_statuses TO dml_admin;
GRANT SELECT ON TABLE ref.booking_statuses TO auditor;


--
-- TOC entry 4285 (class 0 OID 0)
-- Dependencies: 255
-- Name: TABLE segment; Type: ACL; Schema: ref; Owner: postgres
--

GRANT SELECT ON TABLE ref.segment TO app_reader;
GRANT SELECT ON TABLE ref.segment TO app_writer;
GRANT SELECT,INSERT,REFERENCES,DELETE,TRIGGER,TRUNCATE,UPDATE ON TABLE ref.segment TO app_owner;
GRANT SELECT,INSERT,REFERENCES,DELETE,TRIGGER,TRUNCATE,UPDATE ON TABLE ref.segment TO dml_admin;
GRANT SELECT ON TABLE ref.segment TO auditor;
GRANT SELECT,INSERT,REFERENCES,DELETE,TRIGGER,TRUNCATE,UPDATE ON TABLE ref.segment TO ddl_admin;


--
-- TOC entry 4286 (class 0 OID 0)
-- Dependencies: 258
-- Name: TABLE v_bookings_summary; Type: ACL; Schema: app; Owner: app_owner
--

GRANT SELECT ON TABLE app.v_bookings_summary TO app_reader;
GRANT SELECT ON TABLE app.v_bookings_summary TO app_writer;
GRANT SELECT ON TABLE app.v_bookings_summary TO auditor;
GRANT SELECT,INSERT,REFERENCES,DELETE,TRIGGER,TRUNCATE,UPDATE ON TABLE app.v_bookings_summary TO dml_admin;


--
-- TOC entry 4288 (class 0 OID 0)
-- Dependencies: 247
-- Name: TABLE data_change_log; Type: ACL; Schema: audit; Owner: security_admin
--

GRANT SELECT ON TABLE audit.data_change_log TO auditor;


--
-- TOC entry 4292 (class 0 OID 0)
-- Dependencies: 249
-- Name: TABLE function_calls; Type: ACL; Schema: audit; Owner: security_admin
--

GRANT SELECT ON TABLE audit.function_calls TO auditor;
GRANT INSERT ON TABLE audit.function_calls TO svc_audit_logger;


--
-- TOC entry 4294 (class 0 OID 0)
-- Dependencies: 245
-- Name: TABLE login_log; Type: ACL; Schema: audit; Owner: security_admin
--

GRANT SELECT ON TABLE audit.login_log TO auditor;


--
-- TOC entry 4298 (class 0 OID 0)
-- Dependencies: 260
-- Name: TABLE row_change_log; Type: ACL; Schema: audit; Owner: postgres
--

GRANT SELECT ON TABLE audit.row_change_log TO auditor;


--
-- TOC entry 4300 (class 0 OID 0)
-- Dependencies: 261
-- Name: TABLE row_change_log_archive; Type: ACL; Schema: audit; Owner: postgres
--

GRANT SELECT ON TABLE audit.row_change_log_archive TO auditor;


--
-- TOC entry 4302 (class 0 OID 0)
-- Dependencies: 259
-- Name: SEQUENCE row_change_log_change_id_seq; Type: ACL; Schema: audit; Owner: postgres
--

GRANT SELECT ON SEQUENCE audit.row_change_log_change_id_seq TO auditor;


--
-- TOC entry 4303 (class 0 OID 0)
-- Dependencies: 219
-- Name: SEQUENCE booking_statuses_status_id_seq; Type: ACL; Schema: ref; Owner: app_owner
--

GRANT SELECT,USAGE ON SEQUENCE ref.booking_statuses_status_id_seq TO app_writer;
GRANT ALL ON SEQUENCE ref.booking_statuses_status_id_seq TO dml_admin;


--
-- TOC entry 4306 (class 0 OID 0)
-- Dependencies: 216
-- Name: TABLE countries; Type: ACL; Schema: ref; Owner: app_owner
--

GRANT SELECT ON TABLE ref.countries TO app_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE ref.countries TO app_writer;
GRANT SELECT,INSERT,REFERENCES,DELETE,TRIGGER,TRUNCATE,UPDATE ON TABLE ref.countries TO dml_admin;
GRANT SELECT ON TABLE ref.countries TO auditor;


--
-- TOC entry 4307 (class 0 OID 0)
-- Dependencies: 215
-- Name: SEQUENCE countries_country_id_seq; Type: ACL; Schema: ref; Owner: app_owner
--

GRANT SELECT,USAGE ON SEQUENCE ref.countries_country_id_seq TO app_writer;
GRANT ALL ON SEQUENCE ref.countries_country_id_seq TO dml_admin;


--
-- TOC entry 4308 (class 0 OID 0)
-- Dependencies: 222
-- Name: TABLE payment_methods; Type: ACL; Schema: ref; Owner: app_owner
--

GRANT SELECT ON TABLE ref.payment_methods TO app_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE ref.payment_methods TO app_writer;
GRANT SELECT,INSERT,REFERENCES,DELETE,TRIGGER,TRUNCATE,UPDATE ON TABLE ref.payment_methods TO dml_admin;
GRANT SELECT ON TABLE ref.payment_methods TO auditor;


--
-- TOC entry 4309 (class 0 OID 0)
-- Dependencies: 221
-- Name: SEQUENCE payment_methods_method_id_seq; Type: ACL; Schema: ref; Owner: app_owner
--

GRANT SELECT,USAGE ON SEQUENCE ref.payment_methods_method_id_seq TO app_writer;
GRANT ALL ON SEQUENCE ref.payment_methods_method_id_seq TO dml_admin;


--
-- TOC entry 4310 (class 0 OID 0)
-- Dependencies: 256
-- Name: TABLE role_segment; Type: ACL; Schema: ref; Owner: postgres
--

GRANT SELECT ON TABLE ref.role_segment TO app_reader;
GRANT SELECT ON TABLE ref.role_segment TO app_writer;
GRANT SELECT,INSERT,REFERENCES,DELETE,TRIGGER,TRUNCATE,UPDATE ON TABLE ref.role_segment TO app_owner;
GRANT SELECT,INSERT,REFERENCES,DELETE,TRIGGER,TRUNCATE,UPDATE ON TABLE ref.role_segment TO dml_admin;
GRANT SELECT ON TABLE ref.role_segment TO auditor;
GRANT SELECT,INSERT,REFERENCES,DELETE,TRIGGER,TRUNCATE,UPDATE ON TABLE ref.role_segment TO security_admin;


--
-- TOC entry 4312 (class 0 OID 0)
-- Dependencies: 218
-- Name: TABLE tour_types; Type: ACL; Schema: ref; Owner: app_owner
--

GRANT SELECT ON TABLE ref.tour_types TO app_reader;
GRANT SELECT,INSERT,DELETE,UPDATE ON TABLE ref.tour_types TO app_writer;
GRANT SELECT,INSERT,REFERENCES,DELETE,TRIGGER,TRUNCATE,UPDATE ON TABLE ref.tour_types TO dml_admin;
GRANT SELECT ON TABLE ref.tour_types TO auditor;


--
-- TOC entry 4313 (class 0 OID 0)
-- Dependencies: 217
-- Name: SEQUENCE tour_types_type_id_seq; Type: ACL; Schema: ref; Owner: app_owner
--

GRANT SELECT,USAGE ON SEQUENCE ref.tour_types_type_id_seq TO app_writer;
GRANT ALL ON SEQUENCE ref.tour_types_type_id_seq TO dml_admin;


--
-- TOC entry 4314 (class 0 OID 0)
-- Dependencies: 243
-- Name: TABLE import_bookings; Type: ACL; Schema: stg; Owner: app_owner
--

GRANT SELECT,INSERT,REFERENCES,DELETE,TRIGGER,TRUNCATE,UPDATE ON TABLE stg.import_bookings TO dml_admin;


--
-- TOC entry 4315 (class 0 OID 0)
-- Dependencies: 242
-- Name: SEQUENCE import_bookings_row_no_seq; Type: ACL; Schema: stg; Owner: app_owner
--

GRANT ALL ON SEQUENCE stg.import_bookings_row_no_seq TO dml_admin;


--
-- TOC entry 4316 (class 0 OID 0)
-- Dependencies: 241
-- Name: TABLE import_clients; Type: ACL; Schema: stg; Owner: app_owner
--

GRANT SELECT,INSERT,REFERENCES,DELETE,TRIGGER,TRUNCATE,UPDATE ON TABLE stg.import_clients TO dml_admin;


--
-- TOC entry 4317 (class 0 OID 0)
-- Dependencies: 240
-- Name: SEQUENCE import_clients_row_no_seq; Type: ACL; Schema: stg; Owner: app_owner
--

GRANT ALL ON SEQUENCE stg.import_clients_row_no_seq TO dml_admin;


--
-- TOC entry 2253 (class 826 OID 107489)
-- Name: DEFAULT PRIVILEGES FOR SEQUENCES; Type: DEFAULT ACL; Schema: app; Owner: app_owner
--

ALTER DEFAULT PRIVILEGES FOR ROLE app_owner IN SCHEMA app GRANT SELECT,USAGE ON SEQUENCES TO app_writer;
ALTER DEFAULT PRIVILEGES FOR ROLE app_owner IN SCHEMA app GRANT ALL ON SEQUENCES TO dml_admin;


--
-- TOC entry 2258 (class 826 OID 107493)
-- Name: DEFAULT PRIVILEGES FOR SEQUENCES; Type: DEFAULT ACL; Schema: app; Owner: ddl_admin
--

ALTER DEFAULT PRIVILEGES FOR ROLE ddl_admin IN SCHEMA app GRANT SELECT,USAGE ON SEQUENCES TO app_writer;
ALTER DEFAULT PRIVILEGES FOR ROLE ddl_admin IN SCHEMA app GRANT ALL ON SEQUENCES TO dml_admin;


--
-- TOC entry 2261 (class 826 OID 107487)
-- Name: DEFAULT PRIVILEGES FOR TABLES; Type: DEFAULT ACL; Schema: app; Owner: app_owner
--

ALTER DEFAULT PRIVILEGES FOR ROLE app_owner IN SCHEMA app GRANT SELECT ON TABLES TO app_reader;
ALTER DEFAULT PRIVILEGES FOR ROLE app_owner IN SCHEMA app GRANT SELECT,INSERT,DELETE,UPDATE ON TABLES TO app_writer;
ALTER DEFAULT PRIVILEGES FOR ROLE app_owner IN SCHEMA app GRANT SELECT ON TABLES TO auditor;
ALTER DEFAULT PRIVILEGES FOR ROLE app_owner IN SCHEMA app GRANT SELECT,INSERT,DELETE,UPDATE ON TABLES TO dml_admin;


--
-- TOC entry 2262 (class 826 OID 107491)
-- Name: DEFAULT PRIVILEGES FOR TABLES; Type: DEFAULT ACL; Schema: app; Owner: ddl_admin
--

ALTER DEFAULT PRIVILEGES FOR ROLE ddl_admin IN SCHEMA app GRANT SELECT ON TABLES TO app_reader;
ALTER DEFAULT PRIVILEGES FOR ROLE ddl_admin IN SCHEMA app GRANT SELECT,INSERT,DELETE,UPDATE ON TABLES TO app_writer;
ALTER DEFAULT PRIVILEGES FOR ROLE ddl_admin IN SCHEMA app GRANT SELECT ON TABLES TO auditor;
ALTER DEFAULT PRIVILEGES FOR ROLE ddl_admin IN SCHEMA app GRANT SELECT,INSERT,DELETE,UPDATE ON TABLES TO dml_admin;


--
-- TOC entry 2263 (class 826 OID 107499)
-- Name: DEFAULT PRIVILEGES FOR TABLES; Type: DEFAULT ACL; Schema: audit; Owner: security_admin
--

ALTER DEFAULT PRIVILEGES FOR ROLE security_admin IN SCHEMA audit GRANT SELECT ON TABLES TO auditor;


--
-- TOC entry 2254 (class 826 OID 107490)
-- Name: DEFAULT PRIVILEGES FOR SEQUENCES; Type: DEFAULT ACL; Schema: ref; Owner: app_owner
--

ALTER DEFAULT PRIVILEGES FOR ROLE app_owner IN SCHEMA ref GRANT SELECT,USAGE ON SEQUENCES TO app_writer;
ALTER DEFAULT PRIVILEGES FOR ROLE app_owner IN SCHEMA ref GRANT ALL ON SEQUENCES TO dml_admin;


--
-- TOC entry 2259 (class 826 OID 107494)
-- Name: DEFAULT PRIVILEGES FOR SEQUENCES; Type: DEFAULT ACL; Schema: ref; Owner: ddl_admin
--

ALTER DEFAULT PRIVILEGES FOR ROLE ddl_admin IN SCHEMA ref GRANT SELECT,USAGE ON SEQUENCES TO app_writer;
ALTER DEFAULT PRIVILEGES FOR ROLE ddl_admin IN SCHEMA ref GRANT ALL ON SEQUENCES TO dml_admin;


--
-- TOC entry 2251 (class 826 OID 107488)
-- Name: DEFAULT PRIVILEGES FOR TABLES; Type: DEFAULT ACL; Schema: ref; Owner: app_owner
--

ALTER DEFAULT PRIVILEGES FOR ROLE app_owner IN SCHEMA ref GRANT SELECT ON TABLES TO app_reader;
ALTER DEFAULT PRIVILEGES FOR ROLE app_owner IN SCHEMA ref GRANT SELECT,INSERT,DELETE,UPDATE ON TABLES TO app_writer;
ALTER DEFAULT PRIVILEGES FOR ROLE app_owner IN SCHEMA ref GRANT SELECT,INSERT,DELETE,UPDATE ON TABLES TO dml_admin;


--
-- TOC entry 2256 (class 826 OID 107492)
-- Name: DEFAULT PRIVILEGES FOR TABLES; Type: DEFAULT ACL; Schema: ref; Owner: ddl_admin
--

ALTER DEFAULT PRIVILEGES FOR ROLE ddl_admin IN SCHEMA ref GRANT SELECT ON TABLES TO app_reader;
ALTER DEFAULT PRIVILEGES FOR ROLE ddl_admin IN SCHEMA ref GRANT SELECT,INSERT,DELETE,UPDATE ON TABLES TO app_writer;
ALTER DEFAULT PRIVILEGES FOR ROLE ddl_admin IN SCHEMA ref GRANT SELECT,INSERT,DELETE,UPDATE ON TABLES TO dml_admin;


--
-- TOC entry 2255 (class 826 OID 107496)
-- Name: DEFAULT PRIVILEGES FOR SEQUENCES; Type: DEFAULT ACL; Schema: stg; Owner: app_owner
--

ALTER DEFAULT PRIVILEGES FOR ROLE app_owner IN SCHEMA stg GRANT ALL ON SEQUENCES TO dml_admin;


--
-- TOC entry 2260 (class 826 OID 107498)
-- Name: DEFAULT PRIVILEGES FOR SEQUENCES; Type: DEFAULT ACL; Schema: stg; Owner: ddl_admin
--

ALTER DEFAULT PRIVILEGES FOR ROLE ddl_admin IN SCHEMA stg GRANT ALL ON SEQUENCES TO dml_admin;


--
-- TOC entry 2252 (class 826 OID 107495)
-- Name: DEFAULT PRIVILEGES FOR TABLES; Type: DEFAULT ACL; Schema: stg; Owner: app_owner
--

ALTER DEFAULT PRIVILEGES FOR ROLE app_owner IN SCHEMA stg GRANT SELECT,INSERT,DELETE,UPDATE ON TABLES TO dml_admin;


--
-- TOC entry 2257 (class 826 OID 107497)
-- Name: DEFAULT PRIVILEGES FOR TABLES; Type: DEFAULT ACL; Schema: stg; Owner: ddl_admin
--

ALTER DEFAULT PRIVILEGES FOR ROLE ddl_admin IN SCHEMA stg GRANT SELECT,INSERT,DELETE,UPDATE ON TABLES TO dml_admin;


-- Completed on 2026-12-10 23:27:35 +07

--
-- PostgreSQL database dump complete
--

