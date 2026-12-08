import ProjectList from "./ProjectList";
import type React from "react";

const Projects: React.FC = () => {
  return (
    <section
      id="projects"
      className="bg-gray-50 dark:bg-gray-800 transition-colors"
    >
      <h2 className="title-font text-4xl font-bold text-center my-8 text-gray-900 dark:text-gray-100">
        PROJECTS
      </h2>
      <ProjectList />
    </section>
  );
};

export default Projects;
