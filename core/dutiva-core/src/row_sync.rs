//! Generic member-owned row replication (Invest first;
//! `docs/specs/generic-replication.md`).
//!
//! A row write is local first: the product table and this outbox change in
//! one store transaction. Sync sends each operation to the server's atomic
//! admission RPC with a durable operation id, then reads the collection
//! again. The server's admission order is the conflict order; device clocks
//! are never compared. Server-owned verdicts never use this path.

use rusqlite::{Connection, params};
use serde_json::Value;
use uuid::Uuid;

use crate::error::Result;
use crate::store::Store;

/// One queued row write.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) struct RowOp {
    /// Outbox order.
    pub seq: i64,
    /// Durable idempotence identity for this exact operation.
    pub op_id: String,
    /// Server table.
    pub table: String,
    /// Stable row id, client-generated for a create.
    pub row_id: String,
    /// `upsert` or `delete`.
    pub op: String,
    /// Whole row for an upsert; `{}` for a delete.
    pub body: String,
    /// RFC 3339 time the member made the write.
    pub write_at: String,
}

/// One row write the server definitively refused, kept until the member
/// dismisses it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RejectedRowWrite {
    /// Outbox order.
    pub seq: i64,
    /// Server table.
    pub table: String,
    /// Stable row id.
    pub row_id: String,
    /// Stable server refusal code.
    pub error: String,
}

/// Queues one row write on an already-open transaction. The caller writes
/// the product row in the same transaction.
pub(crate) fn enqueue(
    conn: &Connection,
    table: &str,
    row_id: &str,
    op: &str,
    body: &Value,
    write_at: &str,
) -> Result<()> {
    conn.execute(
        "INSERT INTO row_outbox (op_id, table_name, row_id, op, body, write_at)
         VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
        params![
            Uuid::new_v4().to_string(),
            table,
            row_id,
            op,
            body.to_string(),
            write_at
        ],
    )?;
    Ok(())
}

impl Store {
    /// Pending row writes, in member order.
    ///
    /// # Errors
    /// Any SQLite failure.
    pub(crate) fn pending_row_ops(&self) -> Result<Vec<RowOp>> {
        let mut stmt = self.conn.prepare(
            "SELECT seq, op_id, table_name, row_id, op, body, write_at FROM row_outbox
             WHERE state = 'pending' ORDER BY seq",
        )?;
        let rows = stmt.query_map([], |r| {
            Ok(RowOp {
                seq: r.get(0)?,
                op_id: r.get(1)?,
                table: r.get(2)?,
                row_id: r.get(3)?,
                op: r.get(4)?,
                body: r.get(5)?,
                write_at: r.get(6)?,
            })
        })?;
        rows.collect::<std::result::Result<Vec<_>, _>>()
            .map_err(Into::into)
    }

    /// Marks one write confirmed (or superseded by a newer server row).
    pub(crate) fn row_op_done(&self, seq: i64) -> Result<()> {
        self.conn
            .execute("DELETE FROM row_outbox WHERE seq = ?1", params![seq])?;
        Ok(())
    }

    /// Marks one write definitively refused.
    pub(crate) fn row_op_rejected(&self, seq: i64, code: &str) -> Result<()> {
        self.conn.execute(
            "UPDATE row_outbox SET state = 'rejected', error = ?2 WHERE seq = ?1",
            params![seq, code],
        )?;
        Ok(())
    }

    /// Row writes the server definitively refused, oldest first.
    ///
    /// # Errors
    /// Any SQLite failure.
    pub(crate) fn rejected_row_writes(&self) -> Result<Vec<RejectedRowWrite>> {
        let mut stmt = self.conn.prepare(
            "SELECT seq, table_name, row_id, error FROM row_outbox
             WHERE state = 'rejected' ORDER BY seq",
        )?;
        let rows = stmt.query_map([], |r| {
            Ok(RejectedRowWrite {
                seq: r.get(0)?,
                table: r.get(1)?,
                row_id: r.get(2)?,
                error: r.get(3)?,
            })
        })?;
        rows.collect::<std::result::Result<Vec<_>, _>>()
            .map_err(Into::into)
    }

    /// Dismisses one refused row write after the member has seen it.
    ///
    /// # Errors
    /// Any SQLite failure.
    pub(crate) fn dismiss_rejected_row_write(&self, seq: i64) -> Result<bool> {
        Ok(self.conn.execute(
            "DELETE FROM row_outbox WHERE seq = ?1 AND state = 'rejected'",
            params![seq],
        )? == 1)
    }

    /// Counts a send that may or may not have arrived.
    pub(crate) fn row_op_attempted(&self, seq: i64) -> Result<()> {
        self.conn.execute(
            "UPDATE row_outbox SET attempts = attempts + 1 WHERE seq = ?1",
            params![seq],
        )?;
        Ok(())
    }
}
