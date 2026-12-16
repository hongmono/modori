use super::*;
use chrono::{DateTime, Datelike, Timelike};

// launchd calendars are unions of five-field cron expressions in Seoul local time.
// Store parsed masks, not arbitrary executable expressions or command strings.
#[derive(Clone)]
pub struct Calendar([u64; 5]);
impl Calendar {
    pub fn parse(spec: &str) -> Result<Self> {
        let mut fields = spec.split_whitespace();
        let mut masks = [0; 5];
        for (index, (lo, hi)) in [(0, 59), (0, 23), (1, 31), (1, 12), (0, 7)]
            .into_iter()
            .enumerate()
        {
            let field = fields.next().ok_or(anyhow!("short calendar"))?;
            if field == "*" {
                continue;
            }
            for piece in field.split(',') {
                let (range, step) = piece.split_once('/').unwrap_or((piece, "1"));
                let step = step.parse::<usize>()?;
                ensure!((1..=60).contains(&step));
                let (a, b) = if range == "*" {
                    (lo, hi)
                } else {
                    let (a, b) = range.split_once('-').unwrap_or((range, range));
                    (a.parse::<u32>()?, b.parse::<u32>()?)
                };
                ensure!(lo <= a && a <= b && b <= hi);
                for n in (a..=b).step_by(step) {
                    masks[index] |= 1 << if index == 4 && n == 7 { 0 } else { n };
                }
            }
        }
        ensure!(fields.next().is_none());
        Ok(Self(masks))
    }
    fn matches(&self, t: DateTime<Utc>) -> bool {
        let has = |i: usize, v: u32| self.0[i] == 0 || self.0[i] & (1 << v) != 0;
        let day = has(2, t.day());
        let week = has(4, t.weekday().num_days_from_sunday());
        has(0, t.minute())
            && has(1, t.hour())
            && has(3, t.month())
            && if self.0[2] != 0 && self.0[4] != 0 {
                day || week
            } else {
                day && week
            }
    }
}
pub fn next(cal: &[Calendar], interval: Option<i64>, after: i64) -> Result<i64> {
    if let Some(n) = interval {
        ensure!(n >= 60 && cal.is_empty());
        return Ok(after + n);
    }
    ensure!(!cal.is_empty());
    let first = after - after.rem_euclid(60) + 60;
    for slot in (first..first + 8 * 366 * 86400).step_by(60) {
        let kst = DateTime::from_timestamp(slot + 9 * 3600, 0).ok_or(anyhow!("invalid slot"))?;
        if cal.iter().any(|rule| rule.matches(kst)) {
            return Ok(slot);
        }
    }
    anyhow::bail!("unreachable calendar")
}

pub fn open(dir: &Path) -> Result<Connection> {
    let db = Connection::open(dir.join("schedule.sqlite"))?;
    db.busy_timeout(Duration::from_secs(3))?;
    db.execute_batch("PRAGMA journal_mode=WAL; PRAGMA synchronous=FULL;
    CREATE TABLE IF NOT EXISTS jobs(id TEXT PRIMARY KEY, rule TEXT NOT NULL, next INTEGER NOT NULL);
    CREATE TABLE IF NOT EXISTS runs(id TEXT NOT NULL, slot INTEGER NOT NULL, started INTEGER NOT NULL, finished INTEGER, outcome TEXT NOT NULL, PRIMARY KEY(id,slot));
    UPDATE runs SET outcome='interrupted',finished=unixepoch() WHERE outcome='running';")?;
    Ok(db)
}
pub fn register(db: &Connection, job: &Job, cal: &[Calendar], now: i64) -> Result<()> {
    let rule = serde_json::to_string(&(&job.cron, job.interval))?;
    db.execute("INSERT INTO jobs VALUES(?1,?2,?3) ON CONFLICT(id) DO UPDATE SET rule=?2,next=?3 WHERE rule!=?2",
        params![job.id,rule,next(cal,job.interval,now)?])?;
    Ok(())
}
// Move the cursor and claim the execution in ONE durable transaction before
// creating a process. A crash after the claim requires manual reconciliation.
pub fn claim(db: &mut Connection, job: &Job, cal: &[Calendar], now: i64) -> Result<Option<i64>> {
    let tx = db.transaction()?;
    let slot: i64 = tx.query_row("SELECT next FROM jobs WHERE id=?1", [&job.id], |r| r.get(0))?;
    if slot > now {
        return Ok(None);
    }
    let following = if let Some(step) = job.interval {
        slot + ((now - slot) / step + 1) * step
    } else {
        next(cal, None, now)?
    };
    tx.execute(
        "UPDATE jobs SET next=?2 WHERE id=?1",
        params![job.id, following],
    )?;
    // A prolonged outage must not publish an obsolete post on another day.
    let stale = job.interval.is_none() && now - slot > 300;
    let created = tx.execute(
        "INSERT OR IGNORE INTO runs VALUES(?1,?2,?3,?4,?5)",
        params![
            job.id,
            slot,
            now,
            stale.then_some(now),
            if stale { "missed" } else { "running" }
        ],
    )?;
    tx.commit()?;
    Ok((!stale && created == 1).then_some(slot))
}

pub fn list(dir: &Path) -> Result<Vec<V>> {
    let db = Connection::open_with_flags(
        dir.join("schedule.sqlite"),
        rusqlite::OpenFlags::SQLITE_OPEN_READ_ONLY,
    )?;
    let mut stmt=db.prepare("SELECT id,next,rule,(SELECT outcome FROM runs r WHERE r.id=j.id ORDER BY slot DESC LIMIT 1) FROM jobs j ORDER BY next")?;
    let rows = stmt.query_map([], |r| {
        Ok((
            r.get::<_, String>(0)?,
            r.get::<_, i64>(1)?,
            r.get::<_, String>(2)?,
            r.get::<_, Option<String>>(3)?,
        ))
    })?;
    rows.map(|row| {
        let (id, slot, rule, note) = row?;
        let at =
            DateTime::<Utc>::from_timestamp(slot, 0).ok_or_else(|| anyhow!("invalid argument"))?;
        let rule: V = serde_json::from_str(&rule)?;
        Ok(json!({"id":id,"at":at.to_rfc3339(),"note":note,"intervalSeconds":rule[1]}))
    })
    .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn kst_claim_crash_and_clock_reversal() -> Result<()> {
        let dir = tempfile::tempdir()?;
        let mut db = open(dir.path())?;
        let mut job = Job {
            id: "publish".into(),
            cron: vec!["30 18 * * *".into()],
            ..Default::default()
        };
        let cal = [Calendar::parse(&job.cron[0])?];
        let slot = Utc::now().timestamp().div_euclid(86400) * 86400 + 9 * 3600 + 1800;
        register(&db, &job, &cal, slot - 60)?;
        assert_eq!(claim(&mut db, &job, &cal, slot - 1)?, None);
        assert_eq!(claim(&mut db, &job, &cal, slot)?, Some(slot));
        drop(db);
        let mut db = open(dir.path())?;
        assert_eq!(list(dir.path())?[0]["note"], "interrupted");
        db.execute("UPDATE jobs SET next=?1", [slot])?;
        assert_eq!(claim(&mut db, &job, &cal, slot + 10)?, None);
        assert_eq!(claim(&mut db, &job, &cal, slot + 86400 + 301)?, None);
        assert_eq!(list(dir.path())?[0]["note"], "missed");
        job.cron.clear();
        job.interval = Some(600);
        register(&db, &job, &[], slot)?;
        assert_eq!(claim(&mut db, &job, &[], slot + 1801)?, Some(slot + 600));
        assert_eq!(claim(&mut db, &job, &[], slot + 1802)?, None);
        assert!(Calendar::parse("60 * * * *").is_err());
        assert!(Calendar::parse("*/0 * * * *").is_err());
        let monthly = Calendar::parse("0 10 2,4 * *")?;
        assert_eq!(next(&[monthly], None, 0)?, 90000);
        Ok(())
    }
}
