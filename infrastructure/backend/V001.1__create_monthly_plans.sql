-- V001.1__create_monthly_plans.sql
-- Missing table required by V002

CREATE TABLE IF NOT EXISTS monthly_plans (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    created_by VARCHAR(255),
    updated_by VARCHAR(255),
    active BOOLEAN DEFAULT TRUE,
    
    name VARCHAR(255) NOT NULL,
    description TEXT,
    reference_month DATE NOT NULL,
    status VARCHAR(50) DEFAULT 'DRAFT'
);
