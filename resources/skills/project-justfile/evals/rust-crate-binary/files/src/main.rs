use std::env;
use std::process::ExitCode;

/// Returns the next tide after `minute`, from a table of (minute of day, label) pairs.
fn next_tide(table: &[(u32, &'static str)], minute: u32) -> Option<(u32, &'static str)> {
    table.iter().copied().find(|(at, _)| *at > minute)
}

fn main() -> ExitCode {
    let table = [(250, "low"), (622, "high"), (1004, "low"), (1371, "high")];
    let minute = env::args()
        .nth(1)
        .and_then(|arg| arg.parse().ok())
        .unwrap_or(0);
    match next_tide(&table, minute) {
        Some((at, label)) => {
            println!("next {label} tide at {:02}:{:02}", at / 60, at % 60);
            ExitCode::SUCCESS
        }
        None => {
            eprintln!("no more tides today");
            ExitCode::FAILURE
        }
    }
}

#[cfg(test)]
mod tests {
    use super::next_tide;

    #[test]
    fn finds_the_next_tide() {
        assert_eq!(
            next_tide(&[(250, "low"), (622, "high")], 300),
            Some((622, "high"))
        );
    }
}
