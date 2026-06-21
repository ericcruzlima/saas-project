-- =============================================================================
-- V001.2: Create tables required by subsequent Flyway migrations
-- =============================================================================
-- Hibernate ddl-auto=update normally creates these, but Flyway runs first.
-- V003 and V005 ALTER TABLE comments / file_attachments without guards,
-- so both tables must exist before those migrations execute.
-- =============================================================================

-- =============================================
-- 1. comments (needed by V003, V005)
-- =============================================
CREATE TABLE IF NOT EXISTS comments (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    entity_type VARCHAR(50) NOT NULL,
    entity_id UUID NOT NULL,
    process_instance_id VARCHAR(255),
    task_definition_key VARCHAR(255),
    task_name VARCHAR(255),
    task_instance_id VARCHAR(255),
    event_id UUID,
    parent_comment_id UUID,
    comment_type VARCHAR(30) NOT NULL DEFAULT 'OBSERVATION',
    content TEXT NOT NULL,
    metadata TEXT,
    resolved BOOLEAN DEFAULT FALSE,
    resolved_at TIMESTAMP,
    resolved_by VARCHAR(255),
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP,
    created_by VARCHAR(255),
    created_by_name VARCHAR(255),
    edited BOOLEAN DEFAULT FALSE,
    version BIGINT
);

CREATE INDEX IF NOT EXISTS idx_comment_entity ON comments(entity_type, entity_id);
CREATE INDEX IF NOT EXISTS idx_comment_process ON comments(process_instance_id);
CREATE INDEX IF NOT EXISTS idx_comment_task ON comments(task_definition_key);
CREATE INDEX IF NOT EXISTS idx_comment_event ON comments(event_id);
CREATE INDEX IF NOT EXISTS idx_comment_parent ON comments(parent_comment_id);
CREATE INDEX IF NOT EXISTS idx_comment_created_at ON comments(created_at);

-- =============================================
-- 2. file_attachments (needed by V005)
-- =============================================
CREATE TABLE IF NOT EXISTS file_attachments (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    entity_type VARCHAR(50) NOT NULL,
    entity_id UUID NOT NULL,
    attachment_type VARCHAR(20) NOT NULL DEFAULT 'FILE',
    file_name VARCHAR(255) NOT NULL,
    content_type VARCHAR(255),
    file_size BIGINT,
    storage_path VARCHAR(1000),
    data BYTEA,
    external_url VARCHAR(2000),
    link_provider VARCHAR(30),
    file_group_id UUID NOT NULL,
    version INTEGER NOT NULL DEFAULT 1,
    is_current_version BOOLEAN NOT NULL DEFAULT TRUE,
    previous_version_id UUID,
    version_notes TEXT,
    category VARCHAR(50),
    description TEXT,
    tags VARCHAR(500),
    process_instance_id VARCHAR(255),
    task_definition_key VARCHAR(255),
    task_name VARCHAR(255),
    uploaded_by VARCHAR(255) NOT NULL,
    uploaded_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_by VARCHAR(255),
    deleted_at TIMESTAMP
);

CREATE INDEX IF NOT EXISTS idx_file_attachment_entity ON file_attachments(entity_type, entity_id);
CREATE INDEX IF NOT EXISTS idx_file_attachment_category ON file_attachments(category);
CREATE INDEX IF NOT EXISTS idx_file_attachment_task ON file_attachments(task_definition_key);
CREATE INDEX IF NOT EXISTS idx_file_attachment_group ON file_attachments(file_group_id);
CREATE INDEX IF NOT EXISTS idx_file_attachment_version ON file_attachments(file_group_id, version);
