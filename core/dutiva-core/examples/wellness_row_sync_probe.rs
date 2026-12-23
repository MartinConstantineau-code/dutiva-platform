//! Local Wellness journal row-sync end-to-end probe.
//!
//! Validation tooling, not a client API: it drives the public Wellness facade
//! against the disposable Supabase-shaped loopback fixture used by
//! `backends/wellness/supabase/tests/member_row_sync_postgrest.py`.

use dutiva_core::{CoreError, WellnessCore};
use std::error::Error;
use std::path::Path;

fn row_state(
    core: &WellnessCore,
    entry_id: &str,
    missing: &str,
) -> Result<(String, bool), Box<dyn Error>> {
    let row = core
        .journal_entries()?
        .into_iter()
        .find(|row| row.id == entry_id)
        .ok_or_else(|| missing.to_owned())?;
    Ok((row.body, row.pending_sync))
}

fn record_state(core: &WellnessCore, item_id: &str) -> Result<(bool, bool), Box<dyn Error>> {
    let row = core
        .record_items()?
        .into_iter()
        .find(|row| row.id == item_id);
    Ok(match row {
        Some(row) => (row.mira_shared, row.pending_sync),
        None => (false, false),
    })
}

type HabitState = (String, Option<String>, bool);
type TickState = (bool, bool);

fn habit_state(core: &WellnessCore, habit_id: &str) -> Result<Option<HabitState>, Box<dyn Error>> {
    Ok(core
        .habits("2026-01-01")?
        .into_iter()
        .find(|row| row.id == habit_id)
        .map(|row| (row.name, row.small_version, row.pending_sync)))
}

fn guide_line_state(
    core: &WellnessCore,
    line_id: &str,
) -> Result<Option<(String, bool)>, Box<dyn Error>> {
    Ok(core
        .guide()?
        .lines
        .into_iter()
        .find(|row| row.id == line_id)
        .map(|row| (row.body, row.pending_sync)))
}

fn write_mode(core: &WellnessCore, email: &str) -> Result<(), Box<dyn Error>> {
    core.verify_code(email, "123456")?;
    let body = "real public core journal round trip";
    let entry_id = core.add_journal_entry(body)?;
    let first = core.sync();
    if !matches!(first, Err(CoreError::Offline)) {
        return Err(format!(
            "first sync after the dropped committed response was {first:?}, not offline"
        )
        .into());
    }
    core.sync()?;
    let (row_body, pending_sync) = row_state(core, &entry_id, "synced journal row missing")?;
    if row_body != body || pending_sync {
        return Err(format!(
            "synced journal row state was wrong: body={row_body:?} pending={pending_sync}"
        )
        .into());
    }
    println!(
        "{}",
        serde_json::json!({
            "entry_id": entry_id,
            "retried_after_lost_response": true,
            "synced_body": row_body,
            "pending_after_retry": pending_sync,
        })
    );
    Ok(())
}

fn record_add_mode(core: &WellnessCore, email: &str, title: &str) -> Result<(), Box<dyn Error>> {
    core.verify_code(email, "123456")?;
    let item_id = core.add_record_item("medication", title, None, None)?;
    core.sync()?;
    let (shared, pending) = record_state(core, &item_id)?;
    if shared || pending {
        return Err(
            format!("synced record state was wrong: shared={shared} pending={pending}").into(),
        );
    }
    println!(
        "{}",
        serde_json::json!({
            "record_item_id": item_id,
            "synced_shared": shared,
            "pending_after_sync": pending,
        })
    );
    Ok(())
}

fn record_share_mode(core: &WellnessCore, item_id: &str) -> Result<(), Box<dyn Error>> {
    core.share_record_item(item_id, true)?;
    let (shared, pending) = record_state(core, item_id)?;
    if !shared || !pending {
        return Err(format!(
            "staged record share state was wrong: shared={shared} pending={pending}"
        )
        .into());
    }
    println!(
        "{}",
        serde_json::json!({
            "shared_record_item_id": item_id,
            "pending_after_share": pending,
        })
    );
    Ok(())
}

fn record_unshare_mode(core: &WellnessCore, item_id: &str) -> Result<(), Box<dyn Error>> {
    core.share_record_item(item_id, false)?;
    let (shared, pending) = record_state(core, item_id)?;
    if shared || !pending {
        return Err(format!(
            "staged record unshare state was wrong: shared={shared} pending={pending}"
        )
        .into());
    }
    println!(
        "{}",
        serde_json::json!({
            "unshared_record_item_id": item_id,
            "pending_after_unshare": pending,
        })
    );
    Ok(())
}

fn record_delete_mode(core: &WellnessCore, item_id: &str) -> Result<(), Box<dyn Error>> {
    core.remove_record_item(item_id)?;
    if core.record_items()?.iter().any(|row| row.id == item_id) {
        return Err("staged record delete remained visible before sync".into());
    }
    println!(
        "{}",
        serde_json::json!({
            "deleted_record_item_id": item_id,
            "hidden_after_local_delete": true,
        })
    );
    Ok(())
}

fn stage_mode(
    core: &WellnessCore,
    email: &str,
    args: &mut impl Iterator<Item = String>,
) -> Result<(), Box<dyn Error>> {
    core.verify_code(email, "123456")?;
    let body = args.next().ok_or("journal body missing")?;
    let entry_id = core.add_journal_entry(&body)?;
    let (row_body, pending_sync) = row_state(core, &entry_id, "staged journal row missing")?;
    if !pending_sync {
        return Err("staged journal row was already synced".into());
    }
    println!(
        "{}",
        serde_json::json!({
            "entry_id": entry_id,
            "staged_body": row_body,
            "pending_after_stage": pending_sync,
        })
    );
    Ok(())
}

fn stage_edit_mode(
    core: &WellnessCore,
    args: &mut impl Iterator<Item = String>,
) -> Result<(), Box<dyn Error>> {
    let entry_id = args.next().ok_or("entry id missing")?;
    let body = args.next().ok_or("journal body missing")?;
    core.edit_journal_entry(&entry_id, &body)?;
    let (row_body, pending_sync) = row_state(core, &entry_id, "edited journal row missing")?;
    if row_body != body || !pending_sync {
        return Err(format!(
            "edited journal row state was wrong: body={row_body:?} pending={pending_sync}"
        )
        .into());
    }
    println!(
        "{}",
        serde_json::json!({
            "edited_entry_id": entry_id,
            "staged_body": row_body,
            "pending_after_edit": pending_sync,
        })
    );
    Ok(())
}

fn habit_add_mode(core: &WellnessCore, email: &str, name: &str) -> Result<(), Box<dyn Error>> {
    core.verify_code(email, "123456")?;
    let habit_id = core.add_habit(name)?;
    core.sync()?;
    let Some((row_name, _, pending)) = habit_state(core, &habit_id)? else {
        return Err("synced habit missing".into());
    };
    if row_name != name || pending {
        return Err(
            format!("synced habit state was wrong: name={row_name:?} pending={pending}").into(),
        );
    }
    println!(
        "{}",
        serde_json::json!({
            "habit_id": habit_id,
            "synced_name": row_name,
            "pending_after_sync": pending,
        })
    );
    Ok(())
}

fn habit_small_mode(core: &WellnessCore, habit_id: &str, text: &str) -> Result<(), Box<dyn Error>> {
    core.set_habit_small_version(habit_id, text)?;
    let Some((_, small, pending)) = habit_state(core, habit_id)? else {
        return Err("edited habit missing".into());
    };
    if small.as_deref() != Some(text) || !pending {
        return Err(
            format!("edited habit state was wrong: small={small:?} pending={pending}").into(),
        );
    }
    println!(
        "{}",
        serde_json::json!({
            "edited_habit_id": habit_id,
            "staged_small_version": text,
            "pending_after_edit": pending,
        })
    );
    Ok(())
}

fn habit_remove_mode(core: &WellnessCore, habit_id: &str) -> Result<(), Box<dyn Error>> {
    core.remove_habit(habit_id)?;
    if habit_state(core, habit_id)?.is_some() {
        return Err("staged habit removal remained visible before sync".into());
    }
    println!(
        "{}",
        serde_json::json!({
            "removed_habit_id": habit_id,
            "hidden_after_local_remove": true,
        })
    );
    Ok(())
}

fn guide_add_mode(core: &WellnessCore, email: &str, body: &str) -> Result<(), Box<dyn Error>> {
    core.verify_code(email, "123456")?;
    let line_id = core.add_guide_line("s1", None, body, None)?;
    core.sync()?;
    let Some((row_body, pending)) = guide_line_state(core, &line_id)? else {
        return Err("synced guide line missing".into());
    };
    if row_body != body || pending {
        return Err(format!(
            "synced guide line state was wrong: body={row_body:?} pending={pending}"
        )
        .into());
    }
    println!(
        "{}",
        serde_json::json!({
            "guide_line_id": line_id,
            "synced_body": row_body,
            "pending_after_sync": pending,
        })
    );
    Ok(())
}

fn guide_edit_mode(core: &WellnessCore, line_id: &str, body: &str) -> Result<(), Box<dyn Error>> {
    core.edit_guide_line(line_id, body, "note")?;
    let Some((row_body, pending)) = guide_line_state(core, line_id)? else {
        return Err("edited guide line missing".into());
    };
    if row_body != body || !pending {
        return Err(format!(
            "edited guide line state was wrong: body={row_body:?} pending={pending}"
        )
        .into());
    }
    println!(
        "{}",
        serde_json::json!({
            "edited_guide_line_id": line_id,
            "staged_body": row_body,
            "pending_after_edit": pending,
        })
    );
    Ok(())
}

fn guide_remove_mode(core: &WellnessCore, line_id: &str) -> Result<(), Box<dyn Error>> {
    core.remove_guide_line(line_id)?;
    if guide_line_state(core, line_id)?.is_some() {
        return Err("staged guide removal remained visible before sync".into());
    }
    println!(
        "{}",
        serde_json::json!({
            "removed_guide_line_id": line_id,
            "hidden_after_local_remove": true,
        })
    );
    Ok(())
}

fn guide_section_mode(
    core: &WellnessCore,
    section: &str,
    shared: bool,
) -> Result<(), Box<dyn Error>> {
    core.set_guide_section_shared(section, shared)?;
    let is_shared = core.guide()?.shared.iter().any(|row| row == section);
    if is_shared != shared {
        return Err(format!(
            "staged guide section state was wrong: section={section} shared={is_shared}"
        )
        .into());
    }
    println!(
        "{}",
        serde_json::json!({
            "guide_section": section,
            "shared": shared,
        })
    );
    Ok(())
}

fn checkin_add_mode(core: &WellnessCore, email: &str, day: &str) -> Result<(), Box<dyn Error>> {
    core.verify_code(email, "123456")?;
    core.save_checkin(
        day,
        Some(2),
        Some(3),
        Some("shared check-in"),
        Some(4),
        true,
    )?;
    core.sync()?;
    let row = core.checkin(day)?.ok_or("synced check-in missing")?;
    if row.mood != Some(2) || row.pending_sync {
        return Err(format!(
            "synced check-in state was wrong: mood={:?} pending={}",
            row.mood, row.pending_sync
        )
        .into());
    }
    println!(
        "{}",
        serde_json::json!({
            "checkin_day": day,
            "synced_mood": row.mood,
            "pending_after_sync": row.pending_sync,
        })
    );
    Ok(())
}

fn checkin_edit_mode(core: &WellnessCore, day: &str, mood: u8) -> Result<(), Box<dyn Error>> {
    core.save_checkin(day, Some(mood), None, Some("edited check-in"), None, true)?;
    let row = core.checkin(day)?.ok_or("edited check-in missing")?;
    if row.mood != Some(mood) || !row.pending_sync {
        return Err(format!(
            "edited check-in state was wrong: mood={:?} pending={}",
            row.mood, row.pending_sync
        )
        .into());
    }
    println!(
        "{}",
        serde_json::json!({
            "edited_checkin_day": day,
            "staged_mood": row.mood,
            "pending_after_edit": row.pending_sync,
        })
    );
    Ok(())
}

fn checkin_clear_content_mode(core: &WellnessCore, day: &str) -> Result<(), Box<dyn Error>> {
    core.save_checkin(day, None, None, None, None, true)?;
    let row = core.checkin(day)?.ok_or("cleared check-in missing")?;
    if row.mood.is_some()
        || row.energy.is_some()
        || row.sensory_load.is_some()
        || row.note.is_some()
        || !row.pending_sync
    {
        return Err(format!(
            "cleared check-in state was wrong: mood={:?} energy={:?} sensory={:?} note={:?} pending={}",
            row.mood, row.energy, row.sensory_load, row.note, row.pending_sync
        )
        .into());
    }
    println!(
        "{}",
        serde_json::json!({
            "cleared_checkin_day": day,
            "pending_after_clear": row.pending_sync,
        })
    );
    Ok(())
}

fn checkin_mode_write(
    core: &WellnessCore,
    day: &str,
    mode: Option<&str>,
) -> Result<(), Box<dyn Error>> {
    core.set_day_mode(day, mode)?;
    let row = core.checkin(day)?.ok_or("day-mode check-in missing")?;
    if row.day_mode.as_deref() != mode || !row.pending_sync {
        return Err(format!(
            "staged day mode was wrong: mode={:?} pending={}",
            row.day_mode, row.pending_sync
        )
        .into());
    }
    println!(
        "{}",
        serde_json::json!({
            "mode_checkin_day": day,
            "staged_mode": row.day_mode,
            "pending_after_mode": row.pending_sync,
        })
    );
    Ok(())
}

fn checkin_get_mode(core: &WellnessCore, day: &str) -> Result<(), Box<dyn Error>> {
    let row = core.checkin(day)?;
    println!(
        "{}",
        serde_json::json!({
            "checkin_day": day,
            "visible": row.is_some(),
            "mood": row.as_ref().map(|row| row.mood),
            "day_mode": row.as_ref().and_then(|row| row.day_mode.clone()),
            "pending_sync": row.as_ref().map(|row| row.pending_sync),
            "refused": row.as_ref().and_then(|row| row.refused.clone()),
            "mode_refused": row.as_ref().and_then(|row| row.mode_refused.clone()),
        })
    );
    Ok(())
}

fn checkin_probe_mode(
    core: &WellnessCore,
    email: &str,
    mode: &str,
    args: &mut impl Iterator<Item = String>,
) -> Result<(), Box<dyn Error>> {
    let day = args.next().ok_or("check-in day missing")?;
    match mode {
        "checkin-add" => checkin_add_mode(core, email, &day),
        "checkin-edit" => {
            let mood = args.next().ok_or("check-in mood missing")?.parse()?;
            checkin_edit_mode(core, &day, mood)
        }
        "checkin-get" => checkin_get_mode(core, &day),
        "checkin-clear-content" => checkin_clear_content_mode(core, &day),
        "mode-set" => {
            let day_mode = args.next().ok_or("day mode missing")?;
            checkin_mode_write(core, &day, Some(&day_mode))
        }
        "mode-clear" => checkin_mode_write(core, &day, None),
        _ => Err(format!("unknown check-in probe mode {mode}").into()),
    }
}

fn checkin_resolution_mode(
    core: &WellnessCore,
    mode: &str,
    args: &mut impl Iterator<Item = String>,
) -> Result<(), Box<dyn Error>> {
    let day = args.next().ok_or("check-in resolution day missing")?;
    let day = day.as_str();
    match mode {
        "checkin-use-server-content" => core.checkin_use_server_content(day)?,
        "checkin-keep-local-content" => core.checkin_keep_local_content(day)?,
        "checkin-use-server-mode" => core.checkin_use_server_mode(day)?,
        "checkin-keep-local-mode" => core.checkin_keep_local_mode(day)?,
        _ => return Err(format!("unknown check-in resolution mode {mode}").into()),
    }
    let row = core.checkin(day)?;
    println!(
        "{}",
        serde_json::json!({
            "resolved_checkin_day": day,
            "resolution": mode,
            "visible": row.is_some(),
            "mood": row.as_ref().map(|row| row.mood),
            "day_mode": row.as_ref().and_then(|row| row.day_mode.clone()),
            "pending_sync": row.as_ref().map(|row| row.pending_sync),
            "refused": row.as_ref().and_then(|row| row.refused.clone()),
            "mode_refused": row.as_ref().and_then(|row| row.mode_refused.clone()),
        })
    );
    Ok(())
}

fn pull_mode(core: &WellnessCore, email: &str) -> Result<(), Box<dyn Error>> {
    if core.signed_in_email()?.is_none() {
        core.verify_code(email, "123456")?;
    }
    core.sync()?;
    let entries = core
        .journal_entries()?
        .iter()
        .map(|row| {
            serde_json::json!({
                "id": row.id.clone(),
                "body": row.body.clone(),
                "pending_sync": row.pending_sync,
                "sync_error": row.sync_error.clone(),
            })
        })
        .collect::<Vec<_>>();
    let record_items = core
        .record_items()?
        .iter()
        .map(|row| {
            serde_json::json!({
                "id": row.id.clone(),
                "mira_shared": row.mira_shared,
                "pending_sync": row.pending_sync,
                "sync_error": row.sync_error.clone(),
            })
        })
        .collect::<Vec<_>>();
    let today = time::OffsetDateTime::now_utc().date().to_string();
    let habits = core
        .habits(&today)?
        .iter()
        .map(|row| {
            serde_json::json!({
                "id": row.id.clone(),
                "name": row.name.clone(),
                "small_version": row.small_version.clone(),
                "done": row.done,
                "pending_sync": row.pending_sync,
                "habit_pending_sync": row.habit_pending_sync,
                "habit_sync_error": row.habit_sync_error.clone(),
                "tick_pending_sync": row.tick_pending_sync,
                "tick_sync_error": row.tick_sync_error.clone(),
            })
        })
        .collect::<Vec<_>>();
    let guide = core.guide()?;
    let guide_lines = guide
        .lines
        .iter()
        .map(|row| {
            serde_json::json!({
                "id": row.id.clone(),
                "section": row.section.clone(),
                "body": row.body.clone(),
                "pending_sync": row.pending_sync,
                "sync_error": row.sync_error.clone(),
            })
        })
        .collect::<Vec<_>>();
    let checkins = core
        .recent_checkins()?
        .iter()
        .map(|row| {
            serde_json::json!({
                "day": row.day.clone(),
                "mood": row.mood,
                "day_mode": row.day_mode.clone(),
                "pending_sync": row.pending_sync,
                "refused": row.refused.clone(),
                "mode_refused": row.mode_refused.clone(),
            })
        })
        .collect::<Vec<_>>();
    let journey = core.journey_privacy()?;
    println!(
        "{}",
        serde_json::json!({
            "entries": entries,
            "record_items": record_items,
            "habits": habits,
            "guide_lines": guide_lines,
            "guide_shared": guide.shared,
            "checkins": checkins,
            "journey": {
                "mood_chart": journey.mood_chart,
                "milestones": journey.milestones,
                "journal": journey.journal,
                "patterns": journey.patterns,
            },
        })
    );
    Ok(())
}

fn journal_resolution_mode(
    core: &WellnessCore,
    mode: &str,
    args: &mut impl Iterator<Item = String>,
) -> Result<(), Box<dyn Error>> {
    let entry_id = args.next().ok_or("journal entry id missing")?;
    match mode {
        "journal-use-server" => core.journal_use_server_row(&entry_id)?,
        "journal-keep-local" => core.journal_keep_local_row(&entry_id)?,
        _ => return Err(format!("unknown journal resolution mode {mode}").into()),
    }
    let row = core
        .journal_entries()?
        .into_iter()
        .find(|row| row.id == entry_id)
        .ok_or("resolved journal row missing")?;
    println!(
        "{}",
        serde_json::json!({
            "resolved_entry_id": entry_id,
            "body": row.body,
            "pending_sync": row.pending_sync,
            "sync_error": row.sync_error,
        })
    );
    Ok(())
}

fn record_resolution_mode(
    core: &WellnessCore,
    mode: &str,
    args: &mut impl Iterator<Item = String>,
) -> Result<(), Box<dyn Error>> {
    let item_id = args.next().ok_or("record item id missing")?;
    match mode {
        "record-use-server" => core.record_use_server_row(&item_id)?,
        "record-keep-local" => core.record_keep_local_row(&item_id)?,
        _ => return Err(format!("unknown record resolution mode {mode}").into()),
    }
    let row = core
        .record_items()?
        .into_iter()
        .find(|row| row.id == item_id);
    if mode == "record-use-server" && row.is_none() {
        return Err("authoritative record row missing after use-server".into());
    }
    println!(
        "{}",
        serde_json::json!({
            "resolved_record_id": item_id,
            "visible": row.is_some(),
            "mira_shared": row.as_ref().map(|row| row.mira_shared),
            "pending_sync": row.as_ref().map(|row| row.pending_sync),
        })
    );
    Ok(())
}

fn guide_resolution_mode(
    core: &WellnessCore,
    mode: &str,
    args: &mut impl Iterator<Item = String>,
) -> Result<(), Box<dyn Error>> {
    let line_id = args.next().ok_or("guide line id missing")?;
    match mode {
        "guide-use-server" => core.guide_use_server_line(&line_id)?,
        "guide-keep-local" => core.guide_keep_local_line(&line_id)?,
        _ => return Err(format!("unknown guide resolution mode {mode}").into()),
    }
    let row = core
        .guide()?
        .lines
        .into_iter()
        .find(|row| row.id == line_id);
    println!(
        "{}",
        serde_json::json!({
            "resolved_guide_id": line_id,
            "visible": row.is_some(),
            "body": row.as_ref().map(|row| row.body.clone()),
            "pending_sync": row.as_ref().map(|row| row.pending_sync),
            "sync_error": row.as_ref().map(|row| row.sync_error.clone()),
        })
    );
    Ok(())
}

fn habit_resolution_mode(
    core: &WellnessCore,
    mode: &str,
    args: &mut impl Iterator<Item = String>,
) -> Result<(), Box<dyn Error>> {
    let habit_id = args.next().ok_or("habit id missing")?;
    match mode {
        "habit-use-server" => core.habit_use_server_row(&habit_id)?,
        "habit-keep-local" => core.habit_keep_local_row(&habit_id)?,
        _ => return Err(format!("unknown habit resolution mode {mode}").into()),
    }
    let row = core
        .habits("2026-01-01")?
        .into_iter()
        .find(|row| row.id == habit_id);
    println!(
        "{}",
        serde_json::json!({
            "resolved_habit_id": habit_id,
            "resolution": mode,
            "visible": row.is_some(),
            "name": row.as_ref().map(|row| row.name.clone()),
            "small_version": row.as_ref().and_then(|row| row.small_version.clone()),
            "pending_sync": row.as_ref().map(|row| row.pending_sync),
            "habit_pending_sync": row.as_ref().map(|row| row.habit_pending_sync),
            "habit_sync_error": row.as_ref().and_then(|row| row.habit_sync_error.clone()),
        })
    );
    Ok(())
}

fn habit_tick_resolution_mode(
    core: &WellnessCore,
    mode: &str,
    args: &mut impl Iterator<Item = String>,
) -> Result<(), Box<dyn Error>> {
    let habit_id = args.next().ok_or("habit id missing")?;
    let day = args.next().ok_or("habit tick day missing")?;
    match mode {
        "habit-tick-use-server" => core.habit_tick_use_server(&habit_id, &day)?,
        "habit-tick-keep-local" => core.habit_tick_keep_local(&habit_id, &day)?,
        _ => return Err(format!("unknown habit tick resolution mode {mode}").into()),
    }
    let row = core
        .habits(&day)?
        .into_iter()
        .find(|row| row.id == habit_id)
        .ok_or("resolved habit missing")?;
    println!(
        "{}",
        serde_json::json!({
            "resolved_habit_id": habit_id,
            "resolved_day": day,
            "resolution": mode,
            "done": row.done,
            "pending_sync": row.pending_sync,
            "tick_pending_sync": row.tick_pending_sync,
            "tick_sync_error": row.tick_sync_error,
        })
    );
    Ok(())
}

fn tick_state(
    core: &WellnessCore,
    _email: &str,
    habit: &str,
    day: &str,
) -> Result<TickState, Box<dyn Error>> {
    core.sync()?;
    let row = core.habits(day)?.into_iter().find(|row| row.id == habit);
    let Some(row) = row else {
        return Err("tick row is missing".into());
    };
    Ok((row.done, row.pending_sync))
}

fn tick_write_mode(
    core: &WellnessCore,
    _email: &str,
    habit: &str,
    day: &str,
    done: bool,
) -> Result<(), Box<dyn Error>> {
    core.set_habit_done(habit, day, done)?;
    let row = core
        .habits(day)?
        .into_iter()
        .find(|row| row.id == habit)
        .ok_or("tick row is missing")?;
    if row.done != done {
        return Err(format!(
            "staged tick state was wrong: habit={habit} day={day} done={}",
            row.done
        )
        .into());
    }
    println!(
        "{}",
        serde_json::json!({
            "tick_habit": habit,
            "tick_day": day,
            "done": done,
        })
    );
    Ok(())
}

fn tick_mode(
    core: &WellnessCore,
    email: &str,
    mode: &str,
    args: &mut impl Iterator<Item = String>,
) -> Result<bool, Box<dyn Error>> {
    if mode == "tick-state" {
        let (Some(habit), Some(day)) = (args.next(), args.next()) else {
            return Err("tick-state needs habit and day".into());
        };
        let (done, pending) = tick_state(core, email, &habit, &day)?;
        println!(
            "{}",
            serde_json::json!({
                "done": done,
                "pending": pending,
            })
        );
        return Ok(true);
    }
    let done = match mode {
        "tick-tick" => true,
        "tick-untick" => false,
        _ => return Ok(false),
    };
    let (Some(habit), Some(day)) = (args.next(), args.next()) else {
        return Err(format!("{mode} needs habit and day").into());
    };
    tick_write_mode(core, email, &habit, &day, done)?;
    Ok(true)
}

fn journey_write_mode(
    core: &WellnessCore,
    email: &str,
    part: &str,
    allowed: bool,
    sync: bool,
) -> Result<(), Box<dyn Error>> {
    core.verify_code(email, "123456")?;
    core.set_journey_privacy(part, allowed)?;
    if sync {
        core.sync()?;
    }
    let journey = core.journey_privacy()?;
    let current = match part {
        "mood_chart" => journey.mood_chart,
        "milestones" => journey.milestones,
        "journal" => journey.journal,
        "patterns" => journey.patterns,
        _ => return Err(format!("unknown journey part {part}").into()),
    };
    if current != allowed {
        return Err(format!("journey part {part} was {current}, not {allowed}").into());
    }
    println!(
        "{}",
        serde_json::json!({
            "journey_part": part,
            "allowed": allowed,
            "synced": sync,
        })
    );
    Ok(())
}

fn journey_error_mode(core: &WellnessCore, part: &str) -> Result<(), Box<dyn Error>> {
    println!(
        "{}",
        serde_json::json!({
            "journey_part": part,
            "sync_error": core.journey_sync_error(part)?,
        })
    );
    Ok(())
}

fn journey_resolution_mode(
    core: &WellnessCore,
    mode: &str,
    part: &str,
) -> Result<(), Box<dyn Error>> {
    match mode {
        "journey-use-server" => core.journey_use_server_part(part)?,
        "journey-keep-local" => core.journey_keep_local_part(part)?,
        _ => return Err(format!("unknown journey resolution mode {mode}").into()),
    }
    let journey = core.journey_privacy()?;
    let allowed = match part {
        "mood_chart" => journey.mood_chart,
        "milestones" => journey.milestones,
        "journal" => journey.journal,
        "patterns" => journey.patterns,
        _ => return Err(format!("unknown journey part {part}").into()),
    };
    println!(
        "{}",
        serde_json::json!({
            "resolved_journey_part": part,
            "allowed": allowed,
        })
    );
    Ok(())
}

fn record_mode(
    core: &WellnessCore,
    email: &str,
    mode: &str,
    args: &mut impl Iterator<Item = String>,
) -> Result<bool, Box<dyn Error>> {
    match mode {
        "record-add" => {
            let title = args.next().ok_or("record title missing")?;
            record_add_mode(core, email, &title)?;
        }
        "record-share" => {
            let item_id = args.next().ok_or("record item id missing")?;
            record_share_mode(core, &item_id)?;
        }
        "record-unshare" => {
            let item_id = args.next().ok_or("record item id missing")?;
            record_unshare_mode(core, &item_id)?;
        }
        "record-delete" => {
            let item_id = args.next().ok_or("record item id missing")?;
            record_delete_mode(core, &item_id)?;
        }
        "record-use-server" | "record-keep-local" => {
            record_resolution_mode(core, mode, args)?;
        }
        _ => return Ok(false),
    }
    Ok(true)
}

fn habit_mode(
    core: &WellnessCore,
    email: &str,
    mode: &str,
    args: &mut impl Iterator<Item = String>,
) -> Result<bool, Box<dyn Error>> {
    match mode {
        "habit-add" => {
            let name = args.next().ok_or("habit name missing")?;
            habit_add_mode(core, email, &name)?;
        }
        "habit-small" => {
            let habit_id = args.next().ok_or("habit id missing")?;
            let text = args.next().ok_or("habit small version missing")?;
            habit_small_mode(core, &habit_id, &text)?;
        }
        "habit-remove" => {
            let habit_id = args.next().ok_or("habit id missing")?;
            habit_remove_mode(core, &habit_id)?;
        }
        "habit-use-server" | "habit-keep-local" => {
            habit_resolution_mode(core, mode, args)?;
        }
        "habit-tick-use-server" | "habit-tick-keep-local" => {
            habit_tick_resolution_mode(core, mode, args)?;
        }
        _ => return Ok(false),
    }
    Ok(true)
}

fn paths_mode(
    core: &WellnessCore,
    email: &str,
    args: &mut impl Iterator<Item = String>,
) -> Result<(), Box<dyn Error>> {
    core.verify_code(email, "123456")?;
    let target_id = args.next().ok_or("path enrollment id missing")?;
    let view = core.paths()?;
    println!(
        "{}",
        serde_json::json!({
            "enrollment_rows": view.enrollments.len(),
            "target_position": view.enrollments.iter().position(|row| row.id == target_id),
            "target_present": view.enrollments.iter().any(|row| row.id == target_id),
        })
    );
    Ok(())
}

fn practice_catalog_mode(
    core: &WellnessCore,
    email: &str,
    args: &mut impl Iterator<Item = String>,
) -> Result<(), Box<dyn Error>> {
    core.verify_code(email, "123456")?;
    let target_exercise = args.next().ok_or("exercise id missing")?;
    let target_path = args.next().ok_or("path id missing")?;
    let step_path = args.next().ok_or("step path id missing")?;
    let target_step_position: u32 = args.next().ok_or("path step position missing")?.parse()?;
    let exercises = core.exercises()?;
    let view = core.paths()?;
    let path = view.paths.iter().find(|row| row.id == step_path);
    println!(
        "{}",
        serde_json::json!({
            "exercise_rows": exercises.len(),
            "target_exercise_present": exercises.iter().any(|row| row.id == target_exercise),
            "path_rows": view.paths.len(),
            "target_path_present": view.paths.iter().any(|row| row.id == target_path),
            "target_path_step_rows": path.map_or(0, |row| row.steps.len()),
            "target_step_present": path.is_some_and(|row| row.steps.iter().any(|step| step.position == target_step_position)),
        })
    );
    Ok(())
}

fn path_step_write_mode(
    core: &WellnessCore,
    email: &str,
    args: &mut impl Iterator<Item = String>,
) -> Result<(), Box<dyn Error>> {
    core.verify_code(email, "123456")?;
    let enrollment_id = args.next().ok_or("path enrollment id missing")?;
    let position: u32 = args.next().ok_or("path step position missing")?.parse()?;
    core.set_path_step(&enrollment_id, position, true)?;
    println!(
        "{}",
        serde_json::json!({
            "enrollment_id": enrollment_id,
            "position": position,
            "write_ok": true,
        })
    );
    Ok(())
}

fn practice_probe_mode(
    core: &WellnessCore,
    email: &str,
    mode: &str,
    args: &mut impl Iterator<Item = String>,
) -> Result<bool, Box<dyn Error>> {
    match mode {
        "paths" => paths_mode(core, email, args)?,
        "practice-catalog" => practice_catalog_mode(core, email, args)?,
        "path-step-write" => path_step_write_mode(core, email, args)?,
        _ => return Ok(false),
    }
    Ok(true)
}

fn main() -> Result<(), Box<dyn Error>> {
    let mut args = std::env::args().skip(1);
    let db = args.next().ok_or("database path missing")?;
    let base = args.next().ok_or("base URL missing")?;
    let email = args.next().ok_or("email missing")?;
    let mode = args.next().unwrap_or_else(|| "write".to_owned());
    let core = WellnessCore::open(Path::new(&db), &[7u8; 32], &base, "anon-test-key")?;
    match mode.as_str() {
        "write" => write_mode(&core, &email)?,
        "delete" => {
            let entry_id = args.next().ok_or("entry id missing")?;
            core.delete_journal_entry(&entry_id)?;
            core.sync()?;
            if core.journal_entries()?.iter().any(|row| row.id == entry_id) {
                return Err("deleted journal row survived resync".into());
            }
            println!(
                "{}",
                serde_json::json!({
                    "deleted_entry_id": entry_id,
                    "absent_after_delete_sync": true,
                })
            );
        }
        "stage" => stage_mode(&core, &email, &mut args)?,
        "stage-edit" => stage_edit_mode(&core, &mut args)?,

        mode if record_mode(&core, &email, mode, &mut args)? => {}
        mode if habit_mode(&core, &email, mode, &mut args)? => {}
        mode if tick_mode(&core, &email, mode, &mut args)? => {}
        "guide-add" => {
            let body = args.next().ok_or("guide body missing")?;
            guide_add_mode(&core, &email, &body)?;
        }
        "guide-edit" => {
            let line_id = args.next().ok_or("guide line id missing")?;
            let body = args.next().ok_or("guide body missing")?;
            guide_edit_mode(&core, &line_id, &body)?;
        }
        "guide-remove" => {
            let line_id = args.next().ok_or("guide line id missing")?;
            guide_remove_mode(&core, &line_id)?;
        }
        "guide-share" => {
            let section = args.next().ok_or("guide section missing")?;
            guide_section_mode(&core, &section, true)?;
        }
        "guide-unshare" => {
            let section = args.next().ok_or("guide section missing")?;
            guide_section_mode(&core, &section, false)?;
        }
        "checkin-add"
        | "checkin-edit"
        | "checkin-get"
        | "checkin-clear-content"
        | "mode-set"
        | "mode-clear" => {
            checkin_probe_mode(&core, &email, &mode, &mut args)?;
        }
        "checkin-use-server-content"
        | "checkin-keep-local-content"
        | "checkin-use-server-mode"
        | "checkin-keep-local-mode" => checkin_resolution_mode(&core, &mode, &mut args)?,
        "journey-set" => {
            let part = args.next().ok_or("journey part missing")?;
            let allowed = args.next().ok_or("journey value missing")? == "true";
            journey_write_mode(&core, &email, &part, allowed, false)?;
        }
        "journey-sync-set" => {
            let part = args.next().ok_or("journey part missing")?;
            let allowed = args.next().ok_or("journey value missing")? == "true";
            journey_write_mode(&core, &email, &part, allowed, true)?;
        }
        "journey-sync-error" => {
            let part = args.next().ok_or("journey part missing")?;
            journey_error_mode(&core, &part)?;
        }
        "journey-use-server" | "journey-keep-local" => {
            let part = args.next().ok_or("journey part missing")?;
            journey_resolution_mode(&core, &mode, &part)?;
        }
        "journal-use-server" | "journal-keep-local" => {
            journal_resolution_mode(&core, &mode, &mut args)?;
        }
        "guide-use-server" | "guide-keep-local" => {
            guide_resolution_mode(&core, &mode, &mut args)?;
        }
        mode if practice_probe_mode(&core, &email, mode, &mut args)? => {}
        "pull" => pull_mode(&core, &email)?,
        other => return Err(format!("unknown probe mode {other}").into()),
    }
    Ok(())
}
