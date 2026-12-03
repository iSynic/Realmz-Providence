use crate::errors::StoreError;
use std::fs;
use std::io::Write;
use std::path::{Path, PathBuf};
use tempfile::NamedTempFile;

pub(super) fn atomic_write(path: &Path, bytes: &[u8]) -> Result<(), StoreError> {
    let path = extended_length_path(path);
    let parent = path
        .parent()
        .expect("portable snapshot path always has a parent");
    fs::create_dir_all(parent)?;
    let mut temporary = NamedTempFile::new_in(parent)?;
    temporary.write_all(bytes)?;
    temporary.as_file().sync_all()?;
    temporary
        .persist(&path)
        .map_err(|error| StoreError::Io(error.error))?;
    Ok(())
}

/// Returns a path that Windows file APIs accept beyond the 260-character
/// MAX_PATH limit.
///
/// `std::fs` adds the `\\?\` prefix itself, but `tempfile`'s persist calls
/// `MoveFileExW` with the path unchanged, so a temporary file in a deep
/// directory cannot be renamed into place ("The system cannot find the path
/// specified", os error 3). Pass the parent given to `NamedTempFile::new_in`
/// and the persist destination through this function. On other platforms,
/// and when the path cannot be made absolute, the path is returned unchanged.
pub fn extended_length_path(path: &Path) -> PathBuf {
    #[cfg(windows)]
    {
        windows_extended_length_path(path)
    }
    #[cfg(not(windows))]
    {
        path.to_path_buf()
    }
}

#[cfg(windows)]
fn windows_extended_length_path(path: &Path) -> PathBuf {
    use std::ffi::OsString;
    use std::os::windows::ffi::{OsStrExt, OsStringExt};
    use std::path::{Component, Prefix};

    // `absolute` resolves `.`, `..` and forward slashes, which verbatim paths
    // would otherwise take literally.
    let Ok(absolute) = std::path::absolute(path) else {
        return path.to_path_buf();
    };
    let prefix = match absolute.components().next() {
        Some(Component::Prefix(prefix)) => prefix.kind(),
        _ => return absolute,
    };
    let wide: Vec<u16> = absolute.as_os_str().encode_wide().collect();
    let extended: Vec<u16> = match prefix {
        Prefix::Disk(_) => r"\\?\".encode_utf16().chain(wide).collect(),
        Prefix::UNC(..) => r"\\?\UNC\"
            .encode_utf16()
            .chain(wide.into_iter().skip(2))
            .collect(),
        _ => return absolute,
    };
    PathBuf::from(OsString::from_wide(&extended))
}

#[cfg(all(test, windows))]
mod tests {
    use super::extended_length_path;
    use std::path::Path;

    #[test]
    fn extended_length_paths_cover_drive_and_unc_forms() {
        assert_eq!(
            extended_length_path(Path::new(r"C:\a\.\b\..\c/d")),
            Path::new(r"\\?\C:\a\c\d")
        );
        assert_eq!(
            extended_length_path(Path::new(r"\\server\share\x")),
            Path::new(r"\\?\UNC\server\share\x")
        );
        assert_eq!(
            extended_length_path(Path::new(r"\\?\C:\already")),
            Path::new(r"\\?\C:\already")
        );
    }
}
