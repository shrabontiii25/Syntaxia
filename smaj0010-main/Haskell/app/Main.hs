{-# LANGUAGE OverloadedStrings #-}

-- | Main module for launching the web server that handles parsing and
-- solving MiniZinc-lite models. This server exposes an API that accepts a
-- model, parses and solves it, and returns the resulting assignment. A
-- second route does the same, but saves the solution to a file.
module Main (main) where

import Assignment (getTime, parseModel, solutionFile, solveProblem)
import Control.Arrow (second)
import Control.Monad.IO.Class (liftIO)
import Data.Aeson (object, (.=))
import Data.Aeson.Key (fromString)
import Data.Text.Lazy (Text, pack, unpack)
import Web.Scotty (ActionM, formParam, json, post, scotty)

-- Magic code to convert key, value pairs to JSON to send back to the server
jsonResponse :: [(String, String)] -> ActionM ()
jsonResponse pairs =
    json $
        object
            [ fromString key .= (pack value :: Text) | (key, value) <- pairs
            ]

-- | Parse and solve model text. 'Left' is an error message with the line
-- and column of the problem, 'Right Nothing' means the model has no
-- solution.
solveModel :: String -> Either String (Maybe [(String, Int)])
solveModel text = solveProblem <$> parseModel text

-- | Write a solution to solution_<time>.out and return the file's name.
saveSolution :: [(String, Int)] -> IO FilePath
saveSolution solution =
    getTime >>= \time ->
        let name = "solution_" ++ time ++ ".out"
         in name <$ writeFile name (solutionFile time solution)

-- | Solve the model sent in the request, then reply with whatever
-- the given function makes of the solution (e.g. saving it to a file).
withSolution :: ([(String, Int)] -> ActionM ()) -> ActionM ()
withSolution reply =
    formParam "model" >>= \modelText ->
        liftIO (putStrLn (unpack (modelText :: Text)))
            *> case solveModel (unpack modelText) of
                Left err -> jsonResponse [("error", err)]
                Right Nothing -> jsonResponse [("result", "No solution")]
                Right (Just solution) -> reply solution

-- ----------------------------------------------------------------------------
-- | Entry point – launches Scotty web server and defines API routes
main :: IO ()
main =
    scotty 3000 $ do
        post "/api/minizinc" $
            withSolution (jsonResponse . map (second show))

        post "/api/save" $
            withSolution $ \solution ->
                liftIO (saveSolution solution) >>= \name ->
                    jsonResponse [("saved", name)]