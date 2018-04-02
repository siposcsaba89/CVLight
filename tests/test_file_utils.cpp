//Link to Boost
//#define BOOST_TEST_DYN_LINK
#define BOOST_TEST_MODULE MyTest
#include <boost/test/unit_test.hpp>

#include <CVLight/file_utils.h>
#include <boost/filesystem.hpp>
#include <boost/foreach.hpp>
#include <iostream>
int add(int i, int j) { return i + j; }



BOOST_AUTO_TEST_SUITE(Foo)

BOOST_AUTO_TEST_CASE(my_test)
{
    // seven ways to detect and report the same error:
    BOOST_CHECK(add(2, 2) == 4);        // #1 continues on error

    BOOST_REQUIRE(add(2, 2) == 4);      // #2 throws on error

    if (add(2, 2) != 4)
        BOOST_ERROR("Ouch...");            // #3 continues on error

    if (add(2, 2) != 4)
        BOOST_FAIL("Ouch...");             // #4 throws on error

    if (add(2, 2) != 4) throw "Ouch..."; // #5 throws on error

    BOOST_CHECK_MESSAGE(add(2, 2) == 4,  // #6 continues on error
        "add(..) result: " << add(2, 2));

    BOOST_CHECK_EQUAL(add(2, 2), 4);	  // #7 continues on error
}



#include <Windows.h>

BOOST_AUTO_TEST_CASE(file_tools)
{
    boost::filesystem::path p("e:\\tools\\boost_1_60_0\\libs\\test\\example\\unit_test_example_04.cpp");
    
    std::cout << p.filename().string() << std::endl;
    std::cout << p.parent_path().string() << std::endl;
    std::cout << p.root_directory().string() << std::endl;

    
    std::cout << cvl::getHome() << std::endl;
    
    BOOST_REQUIRE( !cvl::getHome().empty());

    auto drive_letters = cvl::getRootFolders();

    for (auto & d : drive_letters)
        std::cout << d << std::endl;

    cvl::FilePath path("e:\\tools\\boost_1_60_0\\libs\\test\\");

    for (auto & d : path.getChilds("*.html"))
        std::cout << d.getPath() << std::endl;
}

BOOST_AUTO_TEST_SUITE_END()