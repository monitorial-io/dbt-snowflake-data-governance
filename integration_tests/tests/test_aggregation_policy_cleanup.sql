-- Test that a stale aggregation policy declared in `previous_policy_locations` was cleaned up,
-- and the current-location policy is correctly attached. Only meaningful after
-- `dbt run-operation setup_stale_policy_locations` followed by a second `dbt build`;
-- on a fresh build (nothing stale yet) this also passes trivially.
-- Returns rows if either check fails.
-- depends_on: {{ ref('test_aggregation_policy_cleanup_model') }}
{% set current_db = var("data_governance_database") | upper %}
{% set current_schema = var("policy_store") | upper %}
{% set old_db = var("previous_policy_locations")[0]["database"] | upper %}
{% set old_schema = var("previous_policy_locations")[0]["schema"] | upper %}
{% set model_schema = target.database | upper ~ '.' ~ target.schema | upper %}

with actual_policies as (
    select
        upper(POLICY_NAME) as policy_name,
        upper(POLICY_DB) as policy_db,
        upper(POLICY_SCHEMA) as policy_schema
    from table(information_schema.policy_references(
        ref_entity_name => '{{ model_schema }}.TEST_AGGREGATION_POLICY_CLEANUP_MODEL',
        ref_entity_domain => 'table'
    ))
    where policy_kind = 'AGGREGATION_POLICY'
)

-- stale policy at the declared previous location should have been removed
select 'stale_policy_still_attached' as failure_reason, policy_name, policy_db, policy_schema
from actual_policies
where policy_db = '{{ old_db }}' and policy_schema = '{{ old_schema }}'

union all

-- the current-location policy should be attached
select 'current_location_policy_missing' as failure_reason, cast(null as varchar), cast(null as varchar), cast(null as varchar)
where not exists (
    select 1 from actual_policies
    where policy_db = '{{ current_db }}' and policy_schema = '{{ current_schema }}'
)
