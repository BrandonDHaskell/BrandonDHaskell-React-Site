import { useState, useEffect, useCallback } from "react";
import projects from "../data/projects";
import { preLoadImages } from "../utils/imagePreload";
import ProjectDetail, { type ProjectDetailData } from "./ProjectDetail";
import ProjectItem from "./ProjectItem";
import type React from "react";

// Only preload images that are actually used by active projects
const imageSources = projects
  .map((p) => p.imgSrc)
  .filter((src): src is string => Boolean(src));

const ProjectList: React.FC = () => {
  const [loading, setLoading] = useState(imageSources.length > 0);
  const [selectedProject, setSelectedProject] =
    useState<ProjectDetailData | null>(null);

  useEffect(() => {
    if (imageSources.length === 0) return;

    let cancelled = false;
    // preLoadImages logs failures itself and never rejects
    void preLoadImages(imageSources).then(() => {
      if (!cancelled) setLoading(false);
    });
    return () => {
      cancelled = true;
    };
  }, []);

  const handleSelectProject = useCallback((project: ProjectDetailData) => {
    setSelectedProject(project);
  }, []);

  const handleCloseDetail = useCallback(() => {
    setSelectedProject(null);
  }, []);

  if (loading) {
    return (
      <div className="text-center py-8 text-gray-500 dark:text-gray-400">
        Loading...
      </div>
    );
  }

  return (
    <>
      <div className="project-list flex flex-wrap justify-center m-9 gap-6">
        {projects.map((project) => (
          <ProjectItem
            key={project.name}
            project={project}
            onSelect={handleSelectProject}
          />
        ))}
      </div>
      {selectedProject && (
        <ProjectDetail project={selectedProject} onClose={handleCloseDetail} />
      )}
    </>
  );
};

export default ProjectList;
