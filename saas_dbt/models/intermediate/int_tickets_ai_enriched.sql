{{
    config(
        materialized='incremental',
        unique_key='ticket_id'
    )
}}

WITH cleaned_tickets AS (
    SELECT
        ticket_id,
        customer_id,
        created_at,
        ticket_title,
        ticket_body
    FROM {{ ref('stg_support_tickets') }}

    {% if is_incremental() %}
        WHERE created_at > (SELECT MAX(created_at) FROM {{ this }})
    {% endif %}
)

SELECT
    ticket_id,
    customer_id,
    created_at,
    ticket_title,
    -- Production Cortex AI equivalent: AI_REDACT(ticket_body)
    REGEXP_REPLACE(ticket_body, '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}', '[REDACTED_EMAIL]') AS redacted_body,

    -- Production Cortex AI equivalent: AI_CLASSIFY(ticket_title, ['Billing', 'Bug', 'Feature Request', 'Account Access']):labels[0]::STRING
    CASE
        WHEN LOWER(ticket_title) LIKE '%bug%' OR LOWER(ticket_title) LIKE '%error%' OR LOWER(ticket_title) LIKE '%fail%' THEN 'Bug'
        WHEN LOWER(ticket_title) LIKE '%bill%' OR LOWER(ticket_title) LIKE '%invoice%' THEN 'Billing'
        WHEN LOWER(ticket_title) LIKE '%login%' OR LOWER(ticket_title) LIKE '%access%' THEN 'Account Access'
        ELSE 'Feature Request'
    END AS ticket_category,

    -- Production Cortex AI equivalent: AI_SENTIMENT(ticket_title):categories[0]:sentiment::STRING
    CASE
        WHEN LOWER(ticket_title) LIKE '%broken%' OR LOWER(ticket_title) LIKE '%fail%' OR LOWER(ticket_title) LIKE '%crash%' OR LOWER(ticket_title) LIKE '%error%' THEN 'negative'
        WHEN LOWER(ticket_title) LIKE '%improve%' OR LOWER(ticket_title) LIKE '%support%' THEN 'positive'
        ELSE 'neutral'
    END AS sentiment_label
FROM cleaned_tickets