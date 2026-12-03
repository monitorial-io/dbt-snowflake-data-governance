-- Test that a stale aggregation policy declared in `previous_policy_locations` was cleaned up,
-- and the expected current-location policy (name + entity key) is correctly attached. Only
-- meaningful after `dbt run-operation setup_stale_policy_locations` followed by a second
-- `dbt build`; on a fresh build (nothing stale yet) this also passes trivially.
-- Returns rows if either check fails.
-- depends_on: {{ ref('test_aggregation_policy_cleanup_model') }}
{% set current_db = var("data_governance_database") | upper %}
{% set current_schema = var("policy_store") | upper %}
{% set old_db = var("previous_policy_locations")[0]["database"] | upper %}
{% set old_schema = var("previous_policy_locations")[0]["schema"] | upper %}
{% set expected_policy_name = 'AGG_MIN_GROUP_FIVE' %}
{% set expected_entity_key = 'ID' %}
{% set model_schema = target.database | upper ~ '.' ~ target.schema | upper %}

with actual_policies as (
    select
        upper(POLICY_NAME) as policy_name,
        upper(POLICY_DB) as policy_db,
        upper(POLICY_SCHEMA) as policy_schema,
        upper(REF_ARG_COLUMN_NAMES) as entity_key_columns
    from table(information_schema.policy_references(
        ref_entity_name => '{{ model_schema }}.TEST_AGGREGATION_POLICY_CLEANUP_MODEL',
        ref_entity_domain => 'table'
    ))
    where policy_kind = 'AGGREGATION_POLICY'
)

-- any policy at the declared previous location should have been removed
select 'stale_policy_still_attached' as failure_reason, policy_name, policy_db, policy_schema
from actual_policies
where policy_db = '{{ old_db }}' and policy_schema = '{{ old_schema }}'

union all

-- the expected policy (name + entity key) should be attached at the current location
select 'expected_policy_missing_at_current_location' as failure_reason, cast(null as varchar), cast(null as varchar), cast(null as varchar)
where not exists (
    select 1 from actual_policies
    where policy_db = '{{ current_db }}'
      and policy_schema = '{{ current_schema }}'
      and policy_name = '{{ expected_policy_name }}'
      and entity_key_columns like '%{{ expected_entity_key }}%'
)
