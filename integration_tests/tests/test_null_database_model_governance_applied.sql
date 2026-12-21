-- Test that governance objects are still applied correctly when the compiled model.database
-- is null (see the generate_database_name override in
-- macros/generate_database_name_null_for_test_model.sql and the get_model_schema_full fix in
-- the parent package). Without the fix, the apply_* macros build a malformed '.SCHEMA' lookup
-- and silently find nothing, so none of these objects would be attached.
-- Returns rows if any expected governance object is missing (test fails)
-- depends_on: {{ ref('test_null_database_model') }}
{% set model_schema = target.database | upper ~ '.' ~ target.schema | upper %}

with expected_tag as (
    select 'FULL_NAME' as column_name, 'PII_CLASSIFICATION' as object_name
),
actual_tag as (
    select upper(COLUMN_NAME) as column_name, upper(TAG_NAME) as object_name
    from table(information_schema.tag_references_all_columns('{{ model_schema }}.TEST_NULL_DATABASE_MODEL', 'table'))
    where LEVEL = 'COLUMN'
),
missing_tag as (
    select e.column_name, e.object_name
    from expected_tag e
    left join actual_tag a on e.column_name = a.column_name and e.object_name = a.object_name
    where a.object_name is null
),
expected_policies as (
    select 'RESTRICT_ROWS' as object_name, 'ROW_ACCESS_POLICY' as policy_kind
    union all
    select 'AGG_MIN_GROUP_FIVE', 'AGGREGATION_POLICY'
    union all
    select 'HIDE_COLUMN', 'PROJECTION_POLICY'
),
actual_policies as (
    select upper(POLICY_NAME) as object_name, policy_kind
    from table(information_schema.policy_references(
        ref_entity_name => '{{ model_schema }}.TEST_NULL_DATABASE_MODEL',
        ref_entity_domain => 'table'
    ))
),
missing_policy as (
    select null as column_name, e.object_name
    from expected_policies e
    left join actual_policies a on e.object_name = a.object_name and e.policy_kind = a.policy_kind
    where a.object_name is null
)
select column_name, object_name from missing_tag
union all
select column_name, object_name from missing_policy
