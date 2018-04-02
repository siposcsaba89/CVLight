#pragma once
#include <string>
#include <vector>
namespace cvl
{

std::string getHome();
std::vector<std::string> getRootFolders();

struct FilePath
{
    FilePath(const std::string & fname = "");
    void setPath(const std::string & fname);
    std::string getPath() const;
    std::string getName() const;
    std::string getDirPath() const;
    std::string getParentDir() const;
    std::string getRootDir() const;
    bool isDirectory() const;
    std::vector<FilePath> getChilds(const std::string & pattern);
    std::vector<FilePath> getChildDirs(const std::string & pattern);
    std::vector<FilePath> getChildFiles(const std::string & pattern);

private:
    std::string m_path_str;

};




}