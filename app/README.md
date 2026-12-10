# Musiccella

A new Flutter project.

## Store images

    make musiccella-store

Renders phone, tablet and TV screens with a demo learner (`tool/store/screens_test.dart`), then frames them for the Play Store in `tool/store/build/listing/` (`tool/store/make_listing.py`, needs Chromium, Pillow and rsvg-convert). The listing text is `tool/store/listing.txt`; `make musiccella-listing` uploads both.
