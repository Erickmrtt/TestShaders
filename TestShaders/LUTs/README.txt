Place your .cube LUT files in this folder.

Important: Add the folder to the Xcode target as a Resource so the files are copied into the app bundle at build time.

The app loads all .cube files from the bundle subdirectory "LUTs" on launch.
Alternatively, at runtime you can import .cube files from Files using the Import button in the LUT panel — they are copied into Documents/LUTs and loaded immediately.
