{% macro setup_governance_objects() %}
{#
    Validates that the required governance objects exist before running tests.
    Run before the first `dbt build`:

        dbt run-operation setup_governance_objects

    All tags and policies are provided by the Monitorial Data Governance
    Native App and must already exist in the governance database.

    Required tags (in TAGS schema):
      - pii_classification
      - confidentiality_classification
      - semantic_classification
      - apply_masking_policy
      - default_mask_value

    Required policies (in POLICIES schema):
      - agg_min_group_five (aggregation policy)
      - hide_column (projection policy)
      - restrict_rows (row access policy)

    Also required for the previous-location cleanup tests (`test_row_access_policy_cleanup`,
    `test_aggregation_policy_cleanup`), in the schema declared by the `previous_policy_locations`
    var (DBT_GOVERNANCE_TESTS_POLICIES_OLD by default): a schema that already exists, with the
    executing role granted CREATE ROW ACCESS POLICY and CREATE AGGREGATION POLICY on it (the
    `setup_stale_policy_locations` run-operation creates the same-named `restrict_rows` /
    `agg_min_group_five` policy objects there itself -- it does not create the schema).
#}

{{ log("Integration tests expect the Monitorial Data Governance Native App objects to exist in " ~ var("data_governance_database"), info=True) }}

{% endmacro %}
