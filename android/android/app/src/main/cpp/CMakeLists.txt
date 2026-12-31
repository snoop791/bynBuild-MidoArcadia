cmake_minimum_required(VERSION 3.22.1)
project(mgvretro)

add_library(mgvretro SHARED retro_frontend.cpp)

find_library(log-lib log)
target_link_libraries(mgvretro android ${log-lib} dl)
target_compile_options(mgvretro PRIVATE -std=c++17 -O2 -Wall)
