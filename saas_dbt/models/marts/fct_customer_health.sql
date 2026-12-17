{{ config(materialized='table') }}

SELECT
    customer_id,
    COUNT(ticket_id) AS total_tickets,
    COUNT_IF(ticket_category = 'Bug') AS bug_tickets,
    COUNT_IF(sentiment_label = 'negative') AS negative_tickets,
    CASE
        WHEN COUNT_IF(sentiment_label = 'negative') >= 1
             OR COUNT_IF(ticket_category = 'Bug') >= 2
            THEN 'At Risk'
        ELSE 'Healthy'
    END AS customer_health_status,
    MAX(created_at) AS last_ticket_at
FROM {{ ref('int_tickets_ai_enriched') }}
GROUP BY customer_id