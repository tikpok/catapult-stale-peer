# Attach the lab tests to the upstream test executable, leaving runtime targets intact.
cmake_language(DEFER CALL target_sources tests.catapult.extensions PRIVATE /lab/ReleasePeerTests.cpp)
